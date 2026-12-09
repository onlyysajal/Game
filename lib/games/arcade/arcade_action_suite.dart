import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import '../../core/widgets/privacy_curtain.dart';

// =============================================================================
// SHARED ARCADE HELPERS, PARTICLES & CONFIG
// =============================================================================

class _ArcadeSpark {
  _ArcadeSpark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.life,
    required this.maxLife,
    this.radius = 3.2,
  });

  double x;
  double y;
  double vx;
  double vy;
  Color color;
  double life;
  double maxLife;
  double radius;
}

class _ArcadeFloatingText {
  _ArcadeFloatingText({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.life = 0.85,
    this.maxLife = 0.85,
  });

  double x;
  double y;
  String text;
  Color color;
  double life;
  double maxLife;
}

void _updateSparks(List<_ArcadeSpark> sparks, double dt, {double gravity = 0}) {
  for (int i = sparks.length - 1; i >= 0; i--) {
    final s = sparks[i];
    s.life -= dt;
    if (s.life <= 0) {
      sparks.removeAt(i);
      continue;
    }
    s.vy += gravity * dt;
    s.x += s.vx * dt;
    s.y += s.vy * dt;
  }
}

void _updateFloatingTexts(List<_ArcadeFloatingText> texts, double dt) {
  for (int i = texts.length - 1; i >= 0; i--) {
    final t = texts[i];
    t.life -= dt;
    if (t.life <= 0) {
      texts.removeAt(i);
      continue;
    }
    t.y -= 0.08 * dt;
  }
}

void _paintSparks(Canvas canvas, Size size, List<_ArcadeSpark> sparks) {
  for (final s in sparks) {
    final alpha = (s.life / s.maxLife).clamp(0.0, 1.0);
    final paint = Paint()
      ..color = s.color.withValues(alpha: alpha)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(
      Offset(s.x * size.width, s.y * size.height),
      s.radius * (0.4 + 0.6 * alpha),
      paint,
    );
  }
}

void _paintFloatingTexts(
  Canvas canvas,
  Size size,
  List<_ArcadeFloatingText> texts,
) {
  for (final t in texts) {
    final alpha = (t.life / t.maxLife).clamp(0.0, 1.0);
    final tp = TextPainter(
      text: TextSpan(
        text: t.text,
        style: TextStyle(
          color: t.color.withValues(alpha: alpha),
          fontSize: 15,
          fontWeight: FontWeight.w900,
          shadows: <Shadow>[
            Shadow(
              color: Colors.black.withValues(alpha: alpha * 0.8),
              blurRadius: 6,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        (t.x * size.width - tp.width / 2).clamp(4.0, size.width - tp.width - 4),
        (t.y * size.height - tp.height / 2)
            .clamp(4.0, size.height - tp.height - 4),
      ),
    );
  }
}

class _ResolvedConfig {
  const _ResolvedConfig({
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
    required this.playerNames,
  });

  final bool vsBot;
  final int playerCount;
  final BotDifficulty difficulty;
  final List<String> playerNames;
}

_ResolvedConfig _resolveConfig({
  required GameMeta meta,
  required AppCacheController cache,
  CachedGameState? snapshot,
  GameLaunchConfig? launchConfig,
}) {
  final vsBot = launchConfig?.vsBot ?? snapshot?.vsBot ?? false;
  final rawCount = vsBot
      ? meta.defaultBotSeats
      : (launchConfig?.playerCount ??
          snapshot?.playerCount ??
          meta.minPlayers);
  final playerCount = rawCount.clamp(meta.minPlayers, meta.maxPlayers);
  final difficulty =
      launchConfig?.difficulty ?? snapshot?.difficulty ?? cache.difficultyFor(meta.id);
  final names = launchConfig?.playerNames ??
      (snapshot != null && snapshot.playerNames.isNotEmpty
          ? snapshot.playerNames
          : cache.playerNames);
  return _ResolvedConfig(
    vsBot: vsBot,
    playerCount: playerCount,
    difficulty: difficulty,
    playerNames: names,
  );
}

int? _highestUniqueWinner(List<int> scores) {
  if (scores.isEmpty) return null;
  int best = scores[0];
  int? winner = 0;
  bool tie = false;
  for (int i = 1; i < scores.length; i++) {
    if (scores[i] > best) {
      best = scores[i];
      winner = i;
      tie = false;
    } else if (scores[i] == best) {
      tie = true;
    }
  }
  return tie ? null : winner;
}

Widget _buildReadyOverlay({
  required Color accentColor,
  required String title,
  required String subtitle,
  required String buttonLabel,
  required VoidCallback onStart,
  bool hapticsEnabled = true,
}) {
  return Positioned.fill(
    child: Container(
      decoration: BoxDecoration(
        color: ArcadeColors.bgDeep.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(20),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: ArcadeColors.bgSurface.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.55),
              width: 1.5,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: accentColor.withValues(alpha: 0.22),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: accentColor,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ArcadeColors.textSecondary,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              ArcadeButton(
                label: buttonLabel,
                icon: Icons.play_arrow_rounded,
                color: accentColor,
                hapticsEnabled: hapticsEnabled,
                onPressed: onStart,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

BoxDecoration _neonBoardDecoration(Color accent) {
  return BoxDecoration(
    color: ArcadeColors.bgBoard,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(
      color: accent.withValues(alpha: 0.45),
      width: 1.6,
    ),
    boxShadow: <BoxShadow>[
      BoxShadow(
        color: accent.withValues(alpha: 0.16),
        blurRadius: 22,
      ),
    ],
  );
}

// =============================================================================
// 1. PONG SCREEN (GameId.pong)
// =============================================================================

class _PongEngine {
  _PongEngine({required this.vsBot, required this.difficulty});

  static const int winScore = 7;
  static const double paddleWidth = 0.24;
  static const double paddleHeight = 0.024;
  static const double topPaddleY = 0.068;
  static const double bottomPaddleY = 0.932;
  static const double ballRadius = 0.021;

  bool vsBot;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  double bottomPaddleX = 0.5;
  double topPaddleX = 0.5;
  double ballX = 0.5;
  double ballY = 0.5;
  double ballVx = 0.0;
  double ballVy = 0.0;
  double serveDelay = 0.7;
  int serveDirection = 1;
  int rallyHits = 0;

  List<int> scores = <int>[0, 0];
  bool isFinished = false;
  int? winnerIndex;

  final List<Offset> trail = <Offset>[];
  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];
  double _botPhase = 0.0;

  void reset({bool? nextVsBot, BotDifficulty? nextDifficulty}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    bottomPaddleX = 0.5;
    topPaddleX = 0.5;
    scores = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
    sparks.clear();
    _resetBall(towardBottom: _rng.nextBool());
  }

  void _resetBall({required bool towardBottom}) {
    ballX = 0.5;
    ballY = 0.5;
    ballVx = 0;
    ballVy = 0;
    trail.clear();
    serveDelay = 0.65;
    serveDirection = towardBottom ? 1 : -1;
    rallyHits = 0;
  }

  void _launchBall() {
    const baseSpeed = 0.68;
    final angle = (_rng.nextDouble() * 0.8 - 0.4); // radians from vertical
    ballVx = math.sin(angle) * baseSpeed;
    ballVy = math.cos(angle) * baseSpeed * serveDirection;
  }

  double _predictInterceptX() {
    if (ballVy >= 0) return 0.5;
    final timeToTop = (ballY - topPaddleY - ballRadius) / (-ballVy);
    if (timeToTop <= 0) return ballX;
    double projected = ballX + ballVx * timeToTop;
    const minX = ballRadius;
    const maxX = 1.0 - ballRadius;
    final span = maxX - minX;
    double norm = projected - minX;
    while (norm < 0 || norm > span) {
      if (norm < 0) norm = -norm;
      if (norm > span) norm = 2 * span - norm;
    }
    final intercept = minX + norm;
    // Slight tactical offset to angle away from player's paddle.
    final aimSide = bottomPaddleX > 0.5 ? -0.045 : 0.045;
    return (intercept + aimSide).clamp(paddleWidth / 2, 1 - paddleWidth / 2);
  }

  void _updateBot(double dt) {
    _botPhase += dt * 3.2;
    double targetX = 0.5;
    double maxSpeed = 0.6;

    switch (difficulty) {
      case BotDifficulty.easy:
        maxSpeed = 0.54;
        if (ballVy < 0) {
          targetX = ballX + math.sin(_botPhase) * 0.095;
        } else {
          targetX = 0.5 + math.sin(_botPhase * 0.5) * 0.08;
        }
      case BotDifficulty.hard:
        maxSpeed = 1.08;
        if (ballVy < 0) {
          targetX = ballX + ballVx * 0.14;
        } else {
          targetX = 0.5 + (ballX - 0.5) * 0.35;
        }
      case BotDifficulty.superHard:
        maxSpeed = 1.85;
        if (ballVy < 0) {
          targetX = _predictInterceptX();
        } else {
          targetX = 0.5 + (ballX - 0.5) * 0.25;
        }
    }

    targetX = targetX.clamp(paddleWidth / 2, 1.0 - paddleWidth / 2);
    final diff = targetX - topPaddleX;
    final step = maxSpeed * dt;
    if (diff.abs() <= step) {
      topPaddleX = targetX;
    } else {
      topPaddleX += diff.sign * step;
    }
  }

  void _spawnSparks(double x, double y, Color color, int count) {
    for (int i = 0; i < count; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.18 + _rng.nextDouble() * 0.45;
      sparks.add(
        _ArcadeSpark(
          x: x,
          y: y,
          vx: math.cos(a) * spd,
          vy: math.sin(a) * spd,
          color: color,
          life: 0.38 + _rng.nextDouble() * 0.2,
          maxLife: 0.58,
          radius: 3.0,
        ),
      );
    }
  }

  /// Returns event string: 'hit', 'wall', 'score0', 'score1', or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    if (isFinished) return null;

    if (vsBot) {
      _updateBot(dt);
    }

    if (serveDelay > 0) {
      serveDelay -= dt;
      if (serveDelay <= 0) {
        _launchBall();
      }
      return null;
    }

    ballX += ballVx * dt;
    ballY += ballVy * dt;

    trail.add(Offset(ballX, ballY));
    if (trail.length > 11) {
      trail.removeAt(0);
    }

    String? event;

    // Left / right walls
    if (ballX - ballRadius <= 0) {
      ballX = ballRadius;
      ballVx = ballVx.abs();
      _spawnSparks(ballX, ballY, ArcadeColors.textPrimary, 5);
      event = 'wall';
    } else if (ballX + ballRadius >= 1.0) {
      ballX = 1.0 - ballRadius;
      ballVx = -ballVx.abs();
      _spawnSparks(ballX, ballY, ArcadeColors.textPrimary, 5);
      event = 'wall';
    }

    // Bottom paddle collision (P1)
    if (ballVy > 0 &&
        ballY + ballRadius >= bottomPaddleY - paddleHeight / 2 &&
        ballY - ballRadius <= bottomPaddleY + paddleHeight / 2) {
      final halfW = paddleWidth / 2 + ballRadius * 0.45;
      if ((ballX - bottomPaddleX).abs() <= halfW) {
        final rel = ((ballX - bottomPaddleX) / (paddleWidth / 2)).clamp(-1.0, 1.0);
        rallyHits++;
        final speed = (0.68 + rallyHits * 0.032).clamp(0.68, 1.35);
        final bounceAngle = rel * 1.02; // up to ~58 deg
        ballVx = math.sin(bounceAngle) * speed;
        ballVy = -math.cos(bounceAngle) * speed;
        ballY = bottomPaddleY - paddleHeight / 2 - ballRadius;
        _spawnSparks(ballX, ballY, ArcadeColors.cyan, 10);
        event = 'hit';
      }
    }

    // Top paddle collision (P2 / Bot)
    if (ballVy < 0 &&
        ballY - ballRadius <= topPaddleY + paddleHeight / 2 &&
        ballY + ballRadius >= topPaddleY - paddleHeight / 2) {
      final halfW = paddleWidth / 2 + ballRadius * 0.45;
      if ((ballX - topPaddleX).abs() <= halfW) {
        final rel = ((ballX - topPaddleX) / (paddleWidth / 2)).clamp(-1.0, 1.0);
        rallyHits++;
        final speed = (0.68 + rallyHits * 0.032).clamp(0.68, 1.35);
        final bounceAngle = rel * 1.02;
        ballVx = math.sin(bounceAngle) * speed;
        ballVy = math.cos(bounceAngle) * speed;
        ballY = topPaddleY + paddleHeight / 2 + ballRadius;
        _spawnSparks(ballX, ballY, ArcadeColors.coral, 10);
        event = 'hit';
      }
    }

    // Goals
    if (ballY + ballRadius < 0) {
      scores[0]++;
      _spawnSparks(ballX.clamp(0.1, 0.9), 0.04, ArcadeColors.cyan, 18);
      if (scores[0] >= winScore) {
        isFinished = true;
        winnerIndex = 0;
      } else {
        _resetBall(towardBottom: false);
      }
      return 'score0';
    } else if (ballY - ballRadius > 1.0) {
      scores[1]++;
      _spawnSparks(ballX.clamp(0.1, 0.9), 0.96, ArcadeColors.coral, 18);
      if (scores[1] >= winScore) {
        isFinished = true;
        winnerIndex = 1;
      } else {
        _resetBall(towardBottom: true);
      }
      return 'score1';
    }

    return event;
  }
}

class _PongPainter extends CustomPainter {
  _PongPainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _PongEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Court grid lines
    final gridPaint = Paint()
      ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (int i = 1; i < 6; i++) {
      canvas.drawLine(Offset(w * i / 6, 0), Offset(w * i / 6, h), gridPaint);
    }

    // Center circle & dashed midline
    final midY = h / 2;
    canvas.drawCircle(
      Offset(w / 2, midY),
      w * 0.16,
      Paint()
        ..color = ArcadeColors.cyan.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    const dashCount = 14;
    for (int i = 0; i < dashCount; i++) {
      if (i.isOdd) continue;
      final x0 = w * i / dashCount;
      final x1 = w * (i + 0.65) / dashCount;
      canvas.drawLine(
        Offset(x0, midY),
        Offset(x1, midY),
        Paint()
          ..color = ArcadeColors.textMuted.withValues(alpha: 0.45)
          ..strokeWidth = 2,
      );
    }

    // Top & bottom goal edge glow
    canvas.drawLine(
      const Offset(0, 2),
      Offset(w, 2),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.45)
        ..strokeWidth = 3,
    );
    canvas.drawLine(
      Offset(0, h - 2),
      Offset(w, h - 2),
      Paint()
        ..color = ArcadeColors.cyan.withValues(alpha: 0.45)
        ..strokeWidth = 3,
    );

    // Ball trail
    for (int i = 0; i < engine.trail.length; i++) {
      final frac = (i + 1) / (engine.trail.length + 1);
      final pt = engine.trail[i];
      canvas.drawCircle(
        Offset(pt.dx * w, pt.dy * h),
        _PongEngine.ballRadius * w * (0.35 + 0.55 * frac),
        Paint()
          ..color = ArcadeColors.amber.withValues(alpha: frac * 0.36),
      );
    }

    // Paddles
    _drawPaddle(
      canvas,
      size,
      centerX: engine.topPaddleX,
      centerY: _PongEngine.topPaddleY,
      color: ArcadeColors.coral,
    );
    _drawPaddle(
      canvas,
      size,
      centerX: engine.bottomPaddleX,
      centerY: _PongEngine.bottomPaddleY,
      color: ArcadeColors.cyan,
    );

    // Ball
    final ballCenter = Offset(engine.ballX * w, engine.ballY * h);
    final ballR = _PongEngine.ballRadius * w;
    canvas.drawCircle(
      ballCenter,
      ballR * 1.9,
      Paint()
        ..color = ArcadeColors.amber.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      ballCenter,
      ballR,
      Paint()..color = ArcadeColors.textPrimary,
    );
    canvas.drawCircle(
      ballCenter,
      ballR * 0.65,
      Paint()..color = ArcadeColors.amber,
    );

    // Serve countdown ring
    if (engine.serveDelay > 0 && !engine.isFinished) {
      final progress = (engine.serveDelay / 0.65).clamp(0.0, 1.0);
      canvas.drawArc(
        Rect.fromCircle(center: ballCenter, radius: ballR * 2.4),
        -math.pi / 2,
        math.pi * 2 * (1 - progress),
        false,
        Paint()
          ..color = ArcadeColors.cyan.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
    }

    _paintSparks(canvas, size, engine.sparks);
  }

  void _drawPaddle(
    Canvas canvas,
    Size size, {
    required double centerX,
    required double centerY,
    required Color color,
  }) {
    final pw = _PongEngine.paddleWidth * size.width;
    final ph = _PongEngine.paddleHeight * size.height;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(centerX * size.width, centerY * size.height),
        width: pw,
        height: ph,
      ),
      Radius.circular(ph / 2),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawRRect(rect, Paint()..color = color);
    canvas.drawRRect(
      rect.deflate(2),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _PongPainter oldDelegate) => false;
}

class PongScreen extends StatefulWidget {
  const PongScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<PongScreen> createState() => _PongScreenState();
}

class _PongScreenState extends State<PongScreen>
    with SingleTickerProviderStateMixin {
  late final _PongEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  final Map<int, int> _pointerToPlayer = <int, int>{};

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  late String _sessionId;
  bool _started = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.pong);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _PongEngine(vsBot: cfg.vsBot, difficulty: cfg.difficulty);
    _sessionId = 'pong_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_started || _engine.isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.pong);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (!_started) return;
    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'hit') {
      _moveCount++;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    } else if (event == 'wall') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    } else if (event == 'score0' || event == 'score1') {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      if (_engine.isFinished) {
        _finishMatch();
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        setState(() {});
      }
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.pong,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot, nextDifficulty: _difficulty);
      _pointerToPlayer.clear();
      _elapsedSeconds = 0;
      _moveCount = 0;
      _sessionId = 'pong_${DateTime.now().millisecondsSinceEpoch}';
      _started = true;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  void _handlePointerDown(PointerDownEvent e, Size size) {
    if (!_started || _engine.isFinished) return;
    final halfW = _PongEngine.paddleWidth / 2;
    final normX = (e.localPosition.dx / size.width).clamp(halfW, 1.0 - halfW);
    final player = _engine.vsBot
        ? 0
        : (e.localPosition.dy < size.height * 0.5 ? 1 : 0);
    _pointerToPlayer[e.pointer] = player;
    if (player == 0) {
      _engine.bottomPaddleX = normX;
    } else {
      _engine.topPaddleX = normX;
    }
    _repaint.value++;
  }

  void _handlePointerMove(PointerMoveEvent e, Size size) {
    if (!_started || _engine.isFinished) return;
    final player = _pointerToPlayer[e.pointer];
    if (player == null) return;
    final halfW = _PongEngine.paddleWidth / 2;
    final normX = (e.localPosition.dx / size.width).clamp(halfW, 1.0 - halfW);
    if (player == 0) {
      _engine.bottomPaddleX = normX;
    } else {
      _engine.topPaddleX = normX;
    }
    _repaint.value++;
  }

  void _handlePointerUp(PointerEvent e) {
    _pointerToPlayer.remove(e.pointer);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pong);
    final winner = _engine.winnerIndex;
    final winnerName = winner == null
        ? 'Tie'
        : (_engine.vsBot && winner == 1
            ? 'Bot (${_difficulty.label})'
            : (_playerNames.length > winner && _playerNames[winner].isNotEmpty
                ? _playerNames[winner]
                : 'Player ${winner + 1}'));

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.ballVy < 0 ? 1 : 0,
      playerCount: 2,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' / ${_PongEngine.winScore}',
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot
              ? 'Drag anywhere to slide your bottom paddle · First to 7 wins'
              : 'Simultaneous 2P: Top half = P2 · Bottom half = P1',
      isFinished: _engine.isFinished,
      winnerIndex: winner,
      victorySummary: '$winnerName wins ${_engine.scores[0]}–${_engine.scores[1]}!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Container(
                  decoration: _neonBoardDecoration(ArcadeColors.cyan),
                  clipBehavior: Clip.antiAlias,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => _handlePointerDown(e, size),
                    onPointerMove: (e) => _handlePointerMove(e, size),
                    onPointerUp: _handlePointerUp,
                    onPointerCancel: _handlePointerUp,
                    child: CustomPaint(
                      painter: _PongPainter(engine: _engine, repaint: _repaint),
                    ),
                  ),
                ),
                if (!_started)
                  _buildReadyOverlay(
                    accentColor: ArcadeColors.cyan,
                    title: 'NEON PONG',
                    subtitle: _engine.vsBot
                        ? 'Drag bottom half to deflect the ball past Bot (${_difficulty.label}). First to 7 wins!'
                        : 'Two fingers on one screen! Top half controls P2, bottom half controls P1. First to 7 wins!',
                    buttonLabel: 'SERVE BALL',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onStart: () {
                      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                      setState(() => _started = true);
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// =============================================================================
// 2. BREAKOUT SCREEN (GameId.breakout)
// =============================================================================

class _Brick {
  _Brick({
    required this.row,
    required this.col,
    required this.hp,
    required this.maxHp,
    required this.rect,
  });

  final int row;
  final int col;
  int hp;
  final int maxHp;
  final Rect rect;
}

class _BreakoutEngine {
  _BreakoutEngine({required this.vsBot, required this.difficulty});

  static const int rows = 6;
  static const int cols = 8;
  static const double paddleWidth = 0.24;
  static const double paddleHeight = 0.025;
  static const double paddleY = 0.91;
  static const double ballRadius = 0.019;

  bool vsBot;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  List<_Brick> bricks = <_Brick>[];
  double paddleX = 0.5;
  double ballX = 0.5;
  double ballY = 0.86;
  double ballVx = 0.0;
  double ballVy = 0.0;
  double speedScale = 1.0;
  bool waitingLaunch = true;
  double botLaunchDelay = 0.65;
  double turnElapsed = 0.0;

  int activePlayer = 0;
  List<int> scores = <int>[0, 0];
  List<int> lives = <int>[3, 3];
  int combo = 0;
  int wave = 1;
  bool isFinished = false;
  int? winnerIndex;

  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];
  final List<_ArcadeFloatingText> floatingTexts = <_ArcadeFloatingText>[];
  double _botPhase = 0.0;

  void reset({bool? nextVsBot, BotDifficulty? nextDifficulty}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    scores = <int>[0, 0];
    lives = <int>[3, 3];
    activePlayer = 0;
    combo = 0;
    wave = 1;
    speedScale = 1.0;
    isFinished = false;
    winnerIndex = null;
    sparks.clear();
    floatingTexts.clear();
    _buildBricks();
    _resetBallForTurn();
  }

  void _buildBricks() {
    bricks.clear();
    const padX = 0.04;
    const topY = 0.08;
    const gap = 0.012;
    final cellW = (1.0 - padX * 2 - gap * (cols - 1)) / cols;
    const cellH = 0.046;
    for (int r = 0; r < rows; r++) {
      final hp = r < 2 ? 3 : (r < 4 ? 2 : 1);
      for (int c = 0; c < cols; c++) {
        final left = padX + c * (cellW + gap);
        final top = topY + r * (cellH + gap);
        bricks.add(
          _Brick(
            row: r,
            col: c,
            hp: hp,
            maxHp: hp,
            rect: Rect.fromLTWH(left, top, cellW, cellH),
          ),
        );
      }
    }
  }

  void _resetBallForTurn() {
    paddleX = 0.5;
    ballX = 0.5;
    ballY = paddleY - paddleHeight / 2 - ballRadius - 0.005;
    ballVx = 0;
    ballVy = 0;
    combo = 0;
    waitingLaunch = true;
    botLaunchDelay = 0.65;
    turnElapsed = 0.0;
  }

  void launchBall() {
    if (!waitingLaunch || isFinished) return;
    waitingLaunch = false;
    final baseSpeed = 0.68 + (wave - 1) * 0.08;
    final angle = (_rng.nextDouble() * 0.7 - 0.35);
    ballVx = math.sin(angle) * baseSpeed * speedScale;
    ballVy = -math.cos(angle) * baseSpeed * speedScale;
  }

  void _updateBot(double dt) {
    _botPhase += dt * 3.8;
    if (waitingLaunch) {
      botLaunchDelay -= dt;
      if (botLaunchDelay <= 0) {
        launchBall();
      }
      return;
    }

    double targetX = ballX;
    double maxSpeed = 0.7;

    switch (difficulty) {
      case BotDifficulty.easy:
        maxSpeed = 0.58;
        targetX = ballX + math.sin(_botPhase) * 0.085;
      case BotDifficulty.hard:
        maxSpeed = 1.05;
        targetX = ballX + (ballVy > 0 ? ballVx * 0.12 : 0);
      case BotDifficulty.superHard:
        maxSpeed = 1.65;
        if (ballVy > 0) {
          final t = ((paddleY - ballY) / ballVy).clamp(0.0, 1.2);
          double proj = ballX + ballVx * t;
          const minX = ballRadius;
          const maxX = 1.0 - ballRadius;
          final span = maxX - minX;
          double norm = proj - minX;
          while (norm < 0 || norm > span) {
            if (norm < 0) norm = -norm;
            if (norm > span) norm = 2 * span - norm;
          }
          // Aim slightly off-center to slice toward remaining bricks
          final targetBrick = bricks.isNotEmpty ? bricks.last.rect.center.dx : 0.5;
          final offset = (targetBrick - (minX + norm)).clamp(-0.06, 0.06);
          targetX = minX + norm - offset * 0.45;
        } else {
          targetX = 0.5 + (ballX - 0.5) * 0.4;
        }
    }

    targetX = targetX.clamp(paddleWidth / 2, 1.0 - paddleWidth / 2);
    final diff = targetX - paddleX;
    final step = maxSpeed * dt;
    if (diff.abs() <= step) {
      paddleX = targetX;
    } else {
      paddleX += diff.sign * step;
    }
  }

  void _spawnSparks(double x, double y, Color color, int count) {
    for (int i = 0; i < count; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.15 + _rng.nextDouble() * 0.42;
      sparks.add(
        _ArcadeSpark(
          x: x,
          y: y,
          vx: math.cos(a) * spd,
          vy: math.sin(a) * spd,
          color: color,
          life: 0.35 + _rng.nextDouble() * 0.25,
          maxLife: 0.6,
        ),
      );
    }
  }

  Color _brickColor(_Brick b) {
    if (b.hp >= 3) return ArcadeColors.violet;
    if (b.hp == 2) return ArcadeColors.amber;
    return b.row.isEven ? ArcadeColors.cyan : ArcadeColors.emerald;
  }

  /// Returns event: 'brick', 'paddle', 'wall', 'wave', 'drop', or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    _updateFloatingTexts(floatingTexts, dt);
    if (isFinished) return null;

    if (vsBot && activePlayer == 1) {
      _updateBot(dt);
    }

    if (waitingLaunch) {
      ballX = paddleX;
      ballY = paddleY - paddleHeight / 2 - ballRadius - 0.005;
      return null;
    }

    turnElapsed += dt;
    // Escalate speed slightly in long Bot turns so Bot games always stay brisk
    final hyperBoost = (vsBot && activePlayer == 1 && turnElapsed > 20.0)
        ? 1.0 + (turnElapsed - 20.0) * 0.04
        : 1.0;

    ballX += ballVx * hyperBoost * dt;
    ballY += ballVy * hyperBoost * dt;

    String? event;

    // Walls
    if (ballX - ballRadius <= 0) {
      ballX = ballRadius;
      ballVx = ballVx.abs();
      event = 'wall';
    } else if (ballX + ballRadius >= 1.0) {
      ballX = 1.0 - ballRadius;
      ballVx = -ballVx.abs();
      event = 'wall';
    }
    if (ballY - ballRadius <= 0) {
      ballY = ballRadius;
      ballVy = ballVy.abs();
      event = 'wall';
    }

    // Paddle bounce
    if (ballVy > 0 &&
        ballY + ballRadius >= paddleY - paddleHeight / 2 &&
        ballY - ballRadius <= paddleY + paddleHeight / 2) {
      final halfW = paddleWidth / 2 + ballRadius * 0.45;
      if ((ballX - paddleX).abs() <= halfW) {
        final rel = ((ballX - paddleX) / (paddleWidth / 2)).clamp(-1.0, 1.0);
        speedScale = (speedScale * 1.022).clamp(1.0, 1.85);
        final speed = (0.68 + (wave - 1) * 0.08) * speedScale;
        final angle = rel * 1.02;
        ballVx = math.sin(angle) * speed;
        ballVy = -math.cos(angle) * speed;
        ballY = paddleY - paddleHeight / 2 - ballRadius;
        combo = 0;
        _spawnSparks(ballX, ballY, ArcadeColors.playerColor(activePlayer), 7);
        event = 'paddle';
      }
    }

    // Brick collision
    for (int i = bricks.length - 1; i >= 0; i--) {
      final b = bricks[i];
      final closestX = ballX.clamp(b.rect.left, b.rect.right);
      final closestY = ballY.clamp(b.rect.top, b.rect.bottom);
      final dx = ballX - closestX;
      final dy = ballY - closestY;
      if (dx * dx + dy * dy <= ballRadius * ballRadius) {
        final overlapLeft = (ballX + ballRadius) - b.rect.left;
        final overlapRight = b.rect.right - (ballX - ballRadius);
        final overlapTop = (ballY + ballRadius) - b.rect.top;
        final overlapBottom = b.rect.bottom - (ballY - ballRadius);
        final minX = math.min(overlapLeft, overlapRight);
        final minY = math.min(overlapTop, overlapBottom);
        if (minX < minY) {
          ballVx = -ballVx;
        } else {
          ballVy = -ballVy;
        }

        final color = _brickColor(b);
        b.hp--;
        combo++;
        final pts = 10 * combo + (b.hp <= 0 ? 25 : 0);
        scores[activePlayer] += pts;
        _spawnSparks(b.rect.center.dx, b.rect.center.dy, color, b.hp <= 0 ? 12 : 6);
        floatingTexts.add(
          _ArcadeFloatingText(
            x: b.rect.center.dx,
            y: b.rect.center.dy,
            text: combo > 1 ? '+$pts x$combo' : '+$pts',
            color: color,
          ),
        );
        if (b.hp <= 0) {
          bricks.removeAt(i);
        }
        event = 'brick';
        break;
      }
    }

    // Wave cleared
    if (bricks.isEmpty) {
      scores[activePlayer] += 50;
      wave++;
      speedScale = 1.0;
      floatingTexts.add(
        _ArcadeFloatingText(
          x: 0.5,
          y: 0.4,
          text: 'WAVE $wave! +50',
          color: ArcadeColors.amber,
        ),
      );
      _buildBricks();
      _resetBallForTurn();
      return 'wave';
    }

    // Drop past bottom
    if (ballY - ballRadius > 1.0) {
      lives[activePlayer]--;
      _spawnSparks(ballX.clamp(0.1, 0.9), 0.97, ArcadeColors.coral, 16);
      if (lives[0] <= 0 && lives[1] <= 0) {
        isFinished = true;
        winnerIndex = _highestUniqueWinner(scores);
      } else {
        final other = 1 - activePlayer;
        if (lives[other] > 0) {
          activePlayer = other;
        }
        speedScale = 1.0;
        _resetBallForTurn();
      }
      return 'drop';
    }

    return event;
  }
}

class _BreakoutPainter extends CustomPainter {
  _BreakoutPainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _BreakoutEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle grid
    final gridPaint = Paint()
      ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (int i = 1; i < 8; i++) {
      canvas.drawLine(Offset(w * i / 8, 0), Offset(w * i / 8, h), gridPaint);
    }

    // Bricks
    for (final b in engine.bricks) {
      final color = engine._brickColor(b);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          b.rect.left * w,
          b.rect.top * h,
          b.rect.width * w,
          b.rect.height * h,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        r,
        Paint()..color = color.withValues(alpha: 0.25),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      // HP pips inside multi-HP bricks
      if (b.maxHp > 1) {
        for (int p = 0; p < b.hp; p++) {
          final cx = r.left + r.width / 2 + (p - (b.hp - 1) / 2) * 7;
          canvas.drawCircle(
            Offset(cx, r.top + r.height / 2),
            2.2,
            Paint()..color = color,
          );
        }
      }
    }

    // Lives bar at top
    for (int p = 0; p < 2; p++) {
      final pColor = ArcadeColors.playerColor(p);
      final isLeft = p == 0;
      for (int l = 0; l < 3; l++) {
        final cx = isLeft ? 16.0 + l * 14.0 : w - 16.0 - l * 14.0;
        final alive = l < engine.lives[p];
        canvas.drawCircle(
          Offset(cx, 14),
          4.5,
          Paint()
            ..color = alive ? pColor : ArcadeColors.textMuted.withValues(alpha: 0.3),
        );
      }
    }

    // Paddle
    final pColor = ArcadeColors.playerColor(engine.activePlayer);
    final pw = _BreakoutEngine.paddleWidth * w;
    final ph = _BreakoutEngine.paddleHeight * h;
    final pRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(engine.paddleX * w, _BreakoutEngine.paddleY * h),
        width: pw,
        height: ph,
      ),
      Radius.circular(ph / 2),
    );
    canvas.drawRRect(
      pRect,
      Paint()
        ..color = pColor.withValues(alpha: 0.36)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawRRect(pRect, Paint()..color = pColor);

    // Ball
    final bPos = Offset(engine.ballX * w, engine.ballY * h);
    final bR = _BreakoutEngine.ballRadius * w;
    canvas.drawCircle(
      bPos,
      bR * 1.8,
      Paint()
        ..color = pColor.withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawCircle(bPos, bR, Paint()..color = ArcadeColors.textPrimary);

    _paintSparks(canvas, size, engine.sparks);
    _paintFloatingTexts(canvas, size, engine.floatingTexts);
  }

  @override
  bool shouldRepaint(covariant _BreakoutPainter oldDelegate) => false;
}

class BreakoutScreen extends StatefulWidget {
  const BreakoutScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<BreakoutScreen> createState() => _BreakoutScreenState();
}

class _BreakoutScreenState extends State<BreakoutScreen>
    with SingleTickerProviderStateMixin {
  late final _BreakoutEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  late String _sessionId;
  bool _showTurnCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.breakout);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _BreakoutEngine(vsBot: cfg.vsBot, difficulty: cfg.difficulty);
    _engine.reset();
    _sessionId = 'breakout_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _showTurnCurtain || _engine.isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.breakout);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (_showTurnCurtain) return;
    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'brick') {
      _moveCount++;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {});
    } else if (event == 'paddle') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    } else if (event == 'wall') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    } else if (event == 'wave') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.win);
      setState(() {});
    } else if (event == 'drop') {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      if (_engine.isFinished) {
        _finishMatch();
      } else {
        setState(() {
          if (!_engine.vsBot) {
            _showTurnCurtain = true;
          }
        });
      }
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.breakout,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot, nextDifficulty: _difficulty);
      _elapsedSeconds = 0;
      _moveCount = 0;
      _sessionId = 'breakout_${DateTime.now().millisecondsSinceEpoch}';
      _showTurnCurtain = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  String _activeName() {
    if (_engine.vsBot && _engine.activePlayer == 1) {
      return 'Bot (${_difficulty.label})';
    }
    if (_playerNames.length > _engine.activePlayer &&
        _playerNames[_engine.activePlayer].isNotEmpty) {
      return _playerNames[_engine.activePlayer];
    }
    return 'Player ${_engine.activePlayer + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.breakout);
    final winner = _engine.winnerIndex;
    final activeColor = ArcadeColors.playerColor(_engine.activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.activePlayer,
      playerCount: 2,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot && _engine.activePlayer == 1
              ? 'Bot (${_difficulty.label}) is playing · Lives: ${_engine.lives[1]}'
              : _engine.waitingLaunch
                  ? 'Tap or drag paddle to launch · Combo x${math.max(1, _engine.combo)}'
                  : 'Wave ${_engine.wave} · Lives: ${_engine.lives[_engine.activePlayer]} · Combo x${math.max(1, _engine.combo)}',
      isFinished: _engine.isFinished,
      winnerIndex: winner,
      victorySummary: winner == null
          ? 'Tied at ${_engine.scores[0]} points!'
          : '${winner == 1 && _engine.vsBot ? 'Bot (${_difficulty.label})' : (_playerNames.length > winner ? _playerNames[winner] : 'Player ${winner + 1}')} wins ${_engine.scores[0]}–${_engine.scores[1]}!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Container(
                  decoration: _neonBoardDecoration(activeColor),
                  clipBehavior: Clip.antiAlias,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (_engine.vsBot && _engine.activePlayer == 1) return;
                      if (_engine.waitingLaunch) {
                        ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                        setState(() => _engine.launchBall());
                      }
                    },
                    onHorizontalDragStart: (d) {
                      if (_engine.vsBot && _engine.activePlayer == 1) return;
                      const halfW = _BreakoutEngine.paddleWidth / 2;
                      _engine.paddleX =
                          (d.localPosition.dx / size.width).clamp(halfW, 1 - halfW);
                      _repaint.value++;
                    },
                    onHorizontalDragUpdate: (d) {
                      if (_engine.vsBot && _engine.activePlayer == 1) return;
                      const halfW = _BreakoutEngine.paddleWidth / 2;
                      _engine.paddleX =
                          (d.localPosition.dx / size.width).clamp(halfW, 1 - halfW);
                      if (_engine.waitingLaunch) {
                        _engine.launchBall();
                      }
                      _repaint.value++;
                    },
                    child: CustomPaint(
                      painter: _BreakoutPainter(
                        engine: _engine,
                        repaint: _repaint,
                      ),
                    ),
                  ),
                ),
                if (_showTurnCurtain && !_engine.isFinished)
                  Positioned.fill(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: PassDeviceCurtain(
                          playerName: _activeName(),
                          playerColor: activeColor,
                          prompt:
                              '${_engine.lives[_engine.activePlayer]} lives remaining · Wave ${_engine.wave}',
                          buttonLabel: 'READY TO PLAY',
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onReveal: () {
                            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                            setState(() => _showTurnCurtain = false);
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// =============================================================================
// 3. SNAKE SCREEN (GameId.snake)
// =============================================================================

enum _SnakeDir {
  up(0, -1),
  down(0, 1),
  left(-1, 0),
  right(1, 0);

  const _SnakeDir(this.dx, this.dy);
  final int dx;
  final int dy;

  bool isOpposite(_SnakeDir other) => dx == -other.dx && dy == -other.dy;
}

class _SnakeUnit {
  _SnakeUnit({
    required this.body,
    required this.dir,
    required this.color,
  }) : prevBody = List<math.Point<int>>.from(body);

  List<math.Point<int>> body;
  List<math.Point<int>> prevBody;
  _SnakeDir dir;
  final Queue<_SnakeDir> inputQueue = Queue<_SnakeDir>();
  final Color color;
  int score = 0;
  bool alive = true;
  bool grewLastTick = false;

  math.Point<int> get head => body.first;

  void queueDir(_SnakeDir next) {
    final last = inputQueue.isEmpty ? dir : inputQueue.last;
    if (next == last || next.isOpposite(last)) return;
    if (inputQueue.length < 2) {
      inputQueue.add(next);
    }
  }
}

class _SnakeEngine {
  _SnakeEngine({required this.vsBot, required this.difficulty});

  static const int gridSize = 18;
  bool vsBot;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  late List<_SnakeUnit> snakes;
  math.Point<int> food = const math.Point<int>(9, 9);
  math.Point<int>? bonusFood;
  int bonusTicksLeft = 0;

  double tickTimer = 0.0;
  double tickInterval = 0.16;
  bool isFinished = false;
  int? winnerIndex;
  String endReason = '';
  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];

  void reset({bool? nextVsBot, BotDifficulty? nextDifficulty}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    snakes = <_SnakeUnit>[
      _SnakeUnit(
        body: <math.Point<int>>[
          const math.Point<int>(4, 14),
          const math.Point<int>(3, 14),
          const math.Point<int>(2, 14),
        ],
        dir: _SnakeDir.right,
        color: ArcadeColors.cyan,
      ),
      _SnakeUnit(
        body: <math.Point<int>>[
          const math.Point<int>(13, 3),
          const math.Point<int>(14, 3),
          const math.Point<int>(15, 3),
        ],
        dir: _SnakeDir.left,
        color: ArcadeColors.coral,
      ),
    ];
    bonusFood = null;
    bonusTicksLeft = 0;
    tickTimer = 0;
    tickInterval = 0.165;
    isFinished = false;
    winnerIndex = null;
    endReason = '';
    sparks.clear();
    _spawnFood();
  }

  void _spawnFood() {
    final occupied = <math.Point<int>>{
      for (final s in snakes) ...s.body,
      if (bonusFood != null) bonusFood!,
    };
    final open = <math.Point<int>>[];
    for (int y = 0; y < gridSize; y++) {
      for (int x = 0; x < gridSize; x++) {
        final p = math.Point<int>(x, y);
        if (!occupied.contains(p)) open.add(p);
      }
    }
    if (open.isNotEmpty) {
      food = open[_rng.nextInt(open.length)];
    }
    if (bonusFood == null && _rng.nextDouble() < 0.25 && open.length > 5) {
      final b = open[_rng.nextInt(open.length)];
      if (b != food) {
        bonusFood = b;
        bonusTicksLeft = 36;
      }
    }
  }

  bool _inBounds(math.Point<int> p) =>
      p.x >= 0 && p.x < gridSize && p.y >= 0 && p.y < gridSize;

  Set<math.Point<int>> _blockedSet({bool includeTails = true}) {
    final blocked = <math.Point<int>>{};
    for (final s in snakes) {
      if (!s.alive) continue;
      final limit = includeTails ? s.body.length : s.body.length - 1;
      for (int i = 0; i < limit; i++) {
        blocked.add(s.body[i]);
      }
    }
    return blocked;
  }

  int _floodFillCount(math.Point<int> start, Set<math.Point<int>> blocked) {
    if (!_inBounds(start) || blocked.contains(start)) return 0;
    final visited = <math.Point<int>>{start};
    final q = Queue<math.Point<int>>()..add(start);
    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      for (final d in _SnakeDir.values) {
        final nxt = math.Point<int>(cur.x + d.dx, cur.y + d.dy);
        if (_inBounds(nxt) && !blocked.contains(nxt) && visited.add(nxt)) {
          q.add(nxt);
        }
      }
    }
    return visited.length;
  }

  _SnakeDir? _bfsFirstStep(
    math.Point<int> start,
    math.Point<int> target,
    Set<math.Point<int>> blocked,
  ) {
    final visited = <math.Point<int>>{start};
    final q = Queue<List<Object>>()..add(<Object>[start, start]);
    // Store first step directly
    final firstDir = <math.Point<int>, _SnakeDir>{};

    for (final d in _SnakeDir.values) {
      final nxt = math.Point<int>(start.x + d.dx, start.y + d.dy);
      if (!_inBounds(nxt) || blocked.contains(nxt)) continue;
      if (nxt == target) return d;
      visited.add(nxt);
      firstDir[nxt] = d;
      q.add(<Object>[nxt]);
    }

    while (q.isNotEmpty) {
      final item = q.removeFirst();
      final cur = item[0] as math.Point<int>;
      final rootDir = firstDir[cur]!;
      for (final d in _SnakeDir.values) {
        final nxt = math.Point<int>(cur.x + d.dx, cur.y + d.dy);
        if (!_inBounds(nxt) || blocked.contains(nxt) || visited.contains(nxt)) {
          continue;
        }
        if (nxt == target) return rootDir;
        visited.add(nxt);
        firstDir[nxt] = rootDir;
        q.add(<Object>[nxt]);
      }
    }
    return null;
  }

  _SnakeDir _chooseBotDirection() {
    final bot = snakes[1];
    final p1 = snakes[0];
    final candidates = _SnakeDir.values
        .where((d) => !d.isOpposite(bot.dir))
        .toList();

    if (difficulty == BotDifficulty.easy) {
      // Easy: avoids walls only, occasional food drift
      final wallSafe = candidates.where((d) {
        final nxt = math.Point<int>(bot.head.x + d.dx, bot.head.y + d.dy);
        return _inBounds(nxt) && !bot.body.contains(nxt);
      }).toList();
      if (wallSafe.isEmpty) return bot.dir;
      if (_rng.nextDouble() < 0.4) {
        wallSafe.sort((a, b) {
          final da = (bot.head.x + a.dx - food.x).abs() +
              (bot.head.y + a.dy - food.y).abs();
          final db = (bot.head.x + b.dx - food.x).abs() +
              (bot.head.y + b.dy - food.y).abs();
          return da.compareTo(db);
        });
        return wallSafe.first;
      }
      return wallSafe[_rng.nextInt(wallSafe.length)];
    }

    final blocked = _blockedSet(includeTails: false);
    final safe = candidates.where((d) {
      final nxt = math.Point<int>(bot.head.x + d.dx, bot.head.y + d.dy);
      return _inBounds(nxt) && !blocked.contains(nxt);
    }).toList();
    if (safe.isEmpty) return bot.dir;

    final target = bonusFood ?? food;

    if (difficulty == BotDifficulty.hard) {
      final bfs = _bfsFirstStep(bot.head, target, blocked);
      if (bfs != null && safe.contains(bfs)) return bfs;
      // Fallback: pick safe move closest to food
      safe.sort((a, b) {
        final da = (bot.head.x + a.dx - target.x).abs() +
            (bot.head.y + a.dy - target.y).abs();
        final db = (bot.head.x + b.dx - target.x).abs() +
            (bot.head.y + b.dy - target.y).abs();
        return da.compareTo(db);
      });
      return safe.first;
    }

    // Super Hard: BFS + flood-fill space-check avoiding dead-end traps & risky P1 head
    final strictBlocked = _blockedSet(includeTails: true);
    final p1HeadNext = p1.alive
        ? math.Point<int>(p1.head.x + p1.dir.dx, p1.head.y + p1.dir.dy)
        : null;

    final bfs = _bfsFirstStep(bot.head, target, strictBlocked);
    if (bfs != null && safe.contains(bfs)) {
      final nxt = math.Point<int>(bot.head.x + bfs.dx, bot.head.y + bfs.dy);
      final space = _floodFillCount(nxt, strictBlocked);
      final riskyHead = p1HeadNext != null &&
          nxt == p1HeadNext &&
          p1.body.length >= bot.body.length;
      if (space >= bot.body.length + 2 && !riskyHead) {
        return bfs;
      }
    }

    // Evaluate all safe moves by reachable flood-fill area & distance to food
    _SnakeDir bestDir = safe.first;
    int bestScore = -999999;
    for (final d in safe) {
      final nxt = math.Point<int>(bot.head.x + d.dx, bot.head.y + d.dy);
      final space = _floodFillCount(nxt, strictBlocked);
      final dist = (nxt.x - target.x).abs() + (nxt.y - target.y).abs();
      final headPenalty = (p1HeadNext != null &&
              nxt == p1HeadNext &&
              p1.body.length >= bot.body.length)
          ? 200
          : 0;
      final score = (space >= bot.body.length ? 500 : space * 12) +
          space * 4 -
          dist * 3 -
          headPenalty;
      if (score > bestScore) {
        bestScore = score;
        bestDir = d;
      }
    }
    return bestDir;
  }

  /// Returns 'eat', 'crash', or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    if (isFinished) return null;

    tickTimer += dt;
    if (tickTimer < tickInterval) return null;
    tickTimer -= tickInterval;

    if (vsBot && snakes[1].alive) {
      snakes[1].dir = _chooseBotDirection();
    }

    // Consume queued inputs & compute next heads
    final nextHeads = <math.Point<int>>[];
    for (final s in snakes) {
      s.prevBody = List<math.Point<int>>.from(s.body);
      s.grewLastTick = false;
      if (s.inputQueue.isNotEmpty) {
        final q = s.inputQueue.removeFirst();
        if (!q.isOpposite(s.dir)) {
          s.dir = q;
        }
      }
      nextHeads.add(math.Point<int>(s.head.x + s.dir.dx, s.head.y + s.dir.dy));
    }

    if (bonusFood != null) {
      bonusTicksLeft--;
      if (bonusTicksLeft <= 0) bonusFood = null;
    }

    // Check collisions simultaneously
    final crashed = <bool>[false, false];
    for (int i = 0; i < 2; i++) {
      final nh = nextHeads[i];
      if (!_inBounds(nh)) {
        crashed[i] = true;
        continue;
      }
      // Body collisions (excluding tail tip unless that snake grows)
      for (int j = 0; j < 2; j++) {
        final other = snakes[j];
        final limit = other.body.length - 1;
        for (int k = 0; k < limit; k++) {
          if (other.body[k] == nh) {
            crashed[i] = true;
            break;
          }
        }
        if (crashed[i]) break;
      }
    }
    // Head-to-head
    if (nextHeads[0] == nextHeads[1]) {
      crashed[0] = true;
      crashed[1] = true;
    }

    if (crashed[0] || crashed[1]) {
      for (int i = 0; i < 2; i++) {
        if (crashed[i]) {
          snakes[i].alive = false;
          _spawnCellSparks(snakes[i].head, snakes[i].color);
        }
      }
      isFinished = true;
      if (crashed[0] && crashed[1]) {
        if (snakes[0].score == snakes[1].score) {
          winnerIndex = null;
          endReason = 'Double head-on crash — tied at ${snakes[0].score}!';
        } else {
          winnerIndex = snakes[0].score > snakes[1].score ? 0 : 1;
          endReason = 'Simultaneous crash — tiebreak by orb score!';
        }
      } else {
        winnerIndex = crashed[0] ? 1 : 0;
        snakes[winnerIndex!].score += 3;
        endReason = crashed[0]
            ? 'Player 1 crashed into hazard! (+3 survival bonus)'
            : '${vsBot ? 'Bot' : 'Player 2'} crashed into hazard! (+3 survival bonus)';
      }
      return 'crash';
    }

    bool ate = false;
    for (int i = 0; i < 2; i++) {
      final s = snakes[i];
      final nh = nextHeads[i];
      s.body.insert(0, nh);
      if (nh == food) {
        s.score += 1;
        s.grewLastTick = true;
        ate = true;
        _spawnCellSparks(nh, ArcadeColors.emerald);
      } else if (bonusFood != null && nh == bonusFood) {
        s.score += 3;
        s.grewLastTick = true;
        ate = true;
        bonusFood = null;
        _spawnCellSparks(nh, ArcadeColors.amber);
      } else {
        s.body.removeLast();
      }
    }

    if (ate) {
      _spawnFood();
      final maxLen = math.max(snakes[0].body.length, snakes[1].body.length);
      tickInterval = (0.165 - (maxLen - 3) * 0.0025).clamp(0.105, 0.165);
      return 'eat';
    }
    return null;
  }

  void _spawnCellSparks(math.Point<int> cell, Color color) {
    final cx = (cell.x + 0.5) / gridSize;
    final cy = (cell.y + 0.5) / gridSize;
    for (int i = 0; i < 12; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.14 + _rng.nextDouble() * 0.35;
      sparks.add(
        _ArcadeSpark(
          x: cx,
          y: cy,
          vx: math.cos(a) * spd,
          vy: math.sin(a) * spd,
          color: color,
          life: 0.4,
          maxLife: 0.4,
        ),
      );
    }
  }
}

class _SnakePainter extends CustomPainter {
  _SnakePainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _SnakeEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    const n = _SnakeEngine.gridSize;
    final cw = size.width / n;
    final ch = size.height / n;

    // Grid
    final gridPaint = Paint()
      ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (int i = 1; i < n; i++) {
      canvas.drawLine(Offset(cw * i, 0), Offset(cw * i, size.height), gridPaint);
      canvas.drawLine(Offset(0, ch * i), Offset(size.width, ch * i), gridPaint);
    }

    // Food
    _drawOrb(canvas, cw, ch, engine.food, ArcadeColors.emerald, cw * 0.34);
    if (engine.bonusFood != null) {
      _drawOrb(canvas, cw, ch, engine.bonusFood!, ArcadeColors.amber, cw * 0.38);
    }

    final t = (engine.tickTimer / engine.tickInterval).clamp(0.0, 1.0);

    // Snakes
    for (final s in engine.snakes) {
      for (int i = s.body.length - 1; i >= 0; i--) {
        final cur = s.body[i];
        final prev = i < s.prevBody.length ? s.prevBody[i] : cur;
        final ix = prev.x + (cur.x - prev.x) * t;
        final iy = prev.y + (cur.y - prev.y) * t;
        final center = Offset((ix + 0.5) * cw, (iy + 0.5) * ch);
        final isHead = i == 0;
        final radius = isHead ? cw * 0.43 : cw * (0.37 - (i / (s.body.length + 8)) * 0.08);
        final alpha = s.alive ? (isHead ? 1.0 : 0.86) : 0.35;

        if (isHead && s.alive) {
          canvas.drawCircle(
            center,
            radius * 1.5,
            Paint()
              ..color = s.color.withValues(alpha: 0.28)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
          );
        }

        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: radius * 2, height: radius * 2),
            Radius.circular(radius * 0.55),
          ),
          Paint()..color = s.color.withValues(alpha: alpha),
        );

        if (isHead) {
          final ex = s.dir.dx * cw * 0.14;
          final ey = s.dir.dy * ch * 0.14;
          final px = -s.dir.dy * cw * 0.14;
          final py = s.dir.dx * ch * 0.14;
          final eyePaint = Paint()..color = ArcadeColors.bgDeep;
          canvas.drawCircle(center + Offset(ex + px, ey + py), cw * 0.09, eyePaint);
          canvas.drawCircle(center + Offset(ex - px, ey - py), cw * 0.09, eyePaint);
        }
      }
    }

    _paintSparks(canvas, size, engine.sparks);
  }

  void _drawOrb(
    Canvas canvas,
    double cw,
    double ch,
    math.Point<int> p,
    Color color,
    double r,
  ) {
    final c = Offset((p.x + 0.5) * cw, (p.y + 0.5) * ch);
    canvas.drawCircle(
      c,
      r * 1.7,
      Paint()
        ..color = color.withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawCircle(c, r, Paint()..color = color);
    canvas.drawCircle(c, r * 0.45, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _SnakePainter oldDelegate) => false;
}

class SnakeScreen extends StatefulWidget {
  const SnakeScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<SnakeScreen> createState() => _SnakeScreenState();
}

class _SnakeScreenState extends State<SnakeScreen>
    with SingleTickerProviderStateMixin {
  late final _SnakeEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  late String _sessionId;
  bool _started = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;
  Offset? _panAccum;
  int _panOwner = 0;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.snake);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _SnakeEngine(vsBot: cfg.vsBot, difficulty: cfg.difficulty);
    _engine.reset();
    _sessionId = 'snake_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_started || _engine.isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.snake);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (!_started) return;
    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'eat') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() {});
    } else if (event == 'crash') {
      _finishMatch();
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final scores = <int>[_engine.snakes[0].score, _engine.snakes[1].score];
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.snake,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: scores,
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _steer(int playerIndex, _SnakeDir dir) {
    if (!_started || _engine.isFinished) return;
    if (_engine.vsBot && playerIndex != 0) return;
    _engine.snakes[playerIndex].queueDir(dir);
    _moveCount++;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
  }

  void _restart({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot, nextDifficulty: _difficulty);
      _elapsedSeconds = 0;
      _moveCount = 0;
      _sessionId = 'snake_${DateTime.now().millisecondsSinceEpoch}';
      _started = true;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  Widget _buildDPad({
    required int playerIndex,
    required Color color,
    bool inverted = false,
  }) {
    Widget btn(_SnakeDir dir, IconData icon) {
      return Material(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _steer(playerIndex, dir),
          child: Container(
            width: 40,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      );
    }

    final pad = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        btn(_SnakeDir.left, Icons.keyboard_arrow_left_rounded),
        const SizedBox(width: 6),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            btn(_SnakeDir.up, Icons.keyboard_arrow_up_rounded),
            const SizedBox(height: 4),
            btn(_SnakeDir.down, Icons.keyboard_arrow_down_rounded),
          ],
        ),
        const SizedBox(width: 6),
        btn(_SnakeDir.right, Icons.keyboard_arrow_right_rounded),
      ],
    );

    if (!inverted) return pad;
    return Transform.rotate(angle: math.pi, child: pad);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.snake);
    final scores = <int>[_engine.snakes[0].score, _engine.snakes[1].score];

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: 0,
      playerCount: 2,
      scores: scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot
              ? 'Swipe or use D-pad · Outlast & outscore Bot (${_difficulty.label})'
              : 'Dual-Snake Arena: P2 top D-pad (rotated) · P1 bottom D-pad',
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.endReason,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: Column(
        mainAxisSize: MainAxisSize.max,
        children: <Widget>[
          if (!_engine.vsBot) ...<Widget>[
            _buildDPad(
              playerIndex: 1,
              color: ArcadeColors.coral,
              inverted: true,
            ),
            const SizedBox(height: 6),
          ],
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final h = constraints.maxHeight;
                    return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Container(
                          decoration: _neonBoardDecoration(ArcadeColors.emerald),
                          clipBehavior: Clip.antiAlias,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanStart: (d) {
                              _panAccum = Offset.zero;
                              _panOwner = _engine.vsBot
                                  ? 0
                                  : (d.localPosition.dy < h * 0.5 ? 1 : 0);
                            },
                            onPanUpdate: (d) {
                              if (_panAccum == null) return;
                              _panAccum = _panAccum! + d.delta;
                              if (_panAccum!.distance > 16) {
                                final dx = _panAccum!.dx;
                                final dy = _panAccum!.dy;
                                if (dx.abs() > dy.abs()) {
                                  _steer(
                                    _panOwner,
                                    dx > 0 ? _SnakeDir.right : _SnakeDir.left,
                                  );
                                } else {
                                  _steer(
                                    _panOwner,
                                    dy > 0 ? _SnakeDir.down : _SnakeDir.up,
                                  );
                                }
                                _panAccum = null;
                              }
                            },
                            child: CustomPaint(
                              painter: _SnakePainter(
                                engine: _engine,
                                repaint: _repaint,
                              ),
                            ),
                          ),
                        ),
                        if (!_started)
                          _buildReadyOverlay(
                            accentColor: ArcadeColors.emerald,
                            title: 'NEON SNAKE ARENA',
                            subtitle: _engine.vsBot
                                ? 'Steer with swipe or D-pad. Eat green (+1) and gold (+3) orbs while avoiding walls & Bot (${_difficulty.label})!'
                                : 'Simultaneous 2P Tron Arena! P2 steers from top, P1 from bottom. Survive and eat orbs!',
                            buttonLabel: 'START ARENA',
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onStart: () {
                              ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                              setState(() => _started = true);
                            },
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          _buildDPad(playerIndex: 0, color: ArcadeColors.cyan),
        ],
      ),
    );
  }
}

// =============================================================================
// 4. FLAPPY SCREEN (GameId.flappy)
// =============================================================================

class _LaserGate {
  _LaserGate({
    required this.x,
    required this.gapY,
    required this.gapHeight,
  });

  double x;
  double gapY;
  double gapHeight;
  bool passedPlayer = false;
  bool passedBot = false;
}

class _FlappyEngine {
  _FlappyEngine({
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
  });

  static const double birdX = 0.26;
  static const double birdRadius = 0.028;
  static const double gravity = 1.92;
  static const double flapImpulse = -0.60;
  static const double gateWidth = 0.085;

  bool vsBot;
  int playerCount;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  List<int> scores = <int>[0, 0];
  int activePlayer = 0;

  double birdY = 0.5;
  double birdVy = 0.0;
  bool birdAlive = true;

  // Bot live target ghost
  double botY = 0.5;
  double botVy = 0.0;
  bool botAlive = true;
  double _botCooldown = 0.0;
  double _botNoise = 0.0;

  double scrollDistance = 0.0;
  final List<_LaserGate> gates = <_LaserGate>[];
  final List<_ArcadeSpark> thrusters = <_ArcadeSpark>[];
  bool flightStarted = false;
  bool isFinished = false;
  int? winnerIndex;

  void reset({
    bool? nextVsBot,
    int? nextPlayerCount,
    BotDifficulty? nextDifficulty,
  }) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextPlayerCount != null) playerCount = nextPlayerCount;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    scores = List<int>.filled(vsBot ? 2 : playerCount, 0);
    activePlayer = 0;
    isFinished = false;
    winnerIndex = null;
    _resetFlight();
  }

  void _resetFlight() {
    birdY = 0.48;
    birdVy = 0.0;
    birdAlive = true;
    botY = 0.48;
    botVy = 0.0;
    botAlive = vsBot;
    _botCooldown = 0.0;
    _botNoise = 0.0;
    scrollDistance = 0.0;
    flightStarted = false;
    thrusters.clear();
    gates.clear();
    for (int i = 0; i < 4; i++) {
      _spawnGateAt(0.95 + i * 0.48);
    }
  }

  void _spawnGateAt(double x) {
    final passed = scores[activePlayer];
    final gapH = (0.27 - passed * 0.0025).clamp(0.20, 0.27);
    final minY = gapH / 2 + 0.11;
    final maxY = 1.0 - gapH / 2 - 0.11;
    final gapY = minY + _rng.nextDouble() * (maxY - minY);
    gates.add(_LaserGate(x: x, gapY: gapY, gapHeight: gapH));
  }

  void flap() {
    if (isFinished || !birdAlive) return;
    flightStarted = true;
    birdVy = flapImpulse;
    final pColor = ArcadeColors.playerColor(activePlayer);
    for (int i = 0; i < 8; i++) {
      thrusters.add(
        _ArcadeSpark(
          x: birdX - 0.02,
          y: birdY + 0.01,
          vx: -0.22 - _rng.nextDouble() * 0.18,
          vy: 0.18 + _rng.nextDouble() * 0.3,
          color: i.isEven ? pColor : ArcadeColors.amber,
          life: 0.3 + _rng.nextDouble() * 0.15,
          maxLife: 0.45,
          radius: 3.4,
        ),
      );
    }
  }

  bool _checkCollision(double y) {
    if (y - birdRadius <= 0.02 || y + birdRadius >= 0.98) return true;
    for (final g in gates) {
      if (birdX + birdRadius * 0.82 > g.x - gateWidth / 2 &&
          birdX - birdRadius * 0.82 < g.x + gateWidth / 2) {
        final topLimit = g.gapY - g.gapHeight / 2;
        final botLimit = g.gapY + g.gapHeight / 2;
        if (y - birdRadius * 0.82 < topLimit ||
            y + birdRadius * 0.82 > botLimit) {
          return true;
        }
      }
    }
    return false;
  }

  void _updateBotGhost(double dt) {
    if (!botAlive) return;
    _botCooldown -= dt;

    _LaserGate? nextGate;
    for (final g in gates) {
      if (g.x + gateWidth / 2 >= birdX - birdRadius) {
        nextGate = g;
        break;
      }
    }

    final targetY = nextGate?.gapY ?? 0.5;
    double desiredWindow;
    double cooldownMin;
    switch (difficulty) {
      case BotDifficulty.easy:
        _botNoise += dt * 4.5;
        desiredWindow = targetY + math.sin(_botNoise) * 0.075 + 0.03;
        cooldownMin = 0.24;
      case BotDifficulty.hard:
        _botNoise += dt * 3.0;
        desiredWindow = targetY + math.sin(_botNoise) * 0.028 + 0.018;
        cooldownMin = 0.17;
      case BotDifficulty.superHard:
        desiredWindow = targetY + 0.012;
        cooldownMin = 0.13;
    }

    // Flap if falling below safe window (and prevent ceiling smash)
    final safeBottom = (nextGate != null)
        ? nextGate.gapY + nextGate.gapHeight * 0.34
        : 0.65;
    final shouldFlap = (botY > desiredWindow && botVy > -0.05) ||
        (botY > safeBottom && botVy > 0);
    if (shouldFlap && _botCooldown <= 0 && botY > 0.14) {
      botVy = flapImpulse;
      _botCooldown = cooldownMin;
    }

    botVy += gravity * dt;
    botY += botVy * dt;

    if (_checkCollision(botY)) {
      botAlive = false;
    }
  }

  void _fastForwardRemainingBot() {
    // Finish bot's flight using real physics + AI (capped at 60 gates)
    int guard = 0;
    while (botAlive && scores[1] < 60 && guard < 3600) {
      guard++;
      const dt = 0.016;
      final speed = 0.35 + scores[1] * 0.005;
      scrollDistance += speed * dt;
      for (final g in gates) {
        g.x -= speed * dt;
        if (!g.passedBot && g.x < birdX) {
          g.passedBot = true;
          scores[1]++;
        }
      }
      if (gates.isNotEmpty && gates.first.x < -0.12) {
        gates.removeAt(0);
        _spawnGateAt(gates.last.x + 0.48);
      }
      _updateBotGhost(dt);
    }
  }

  /// Returns 'score', 'crash', or null.
  String? step(double dt) {
    _updateSparks(thrusters, dt, gravity: 0.4);
    if (isFinished || !flightStarted) return null;

    final speed = (0.35 + scores[activePlayer] * 0.005).clamp(0.35, 0.58);
    scrollDistance += speed * dt;

    bool scored = false;
    for (final g in gates) {
      g.x -= speed * dt;
      if (!g.passedPlayer && g.x < birdX) {
        g.passedPlayer = true;
        scores[activePlayer]++;
        scored = true;
      }
      if (vsBot && botAlive && !g.passedBot && g.x < birdX) {
        g.passedBot = true;
        scores[1]++;
      }
    }

    if (gates.isNotEmpty && gates.first.x < -0.14) {
      gates.removeAt(0);
      _spawnGateAt(gates.last.x + 0.48);
    }

    if (vsBot) {
      _updateBotGhost(dt);
    }

    birdVy += gravity * dt;
    birdY += birdVy * dt;

    if (_checkCollision(birdY)) {
      birdAlive = false;
      final pColor = ArcadeColors.playerColor(activePlayer);
      for (int i = 0; i < 18; i++) {
        final a = _rng.nextDouble() * math.pi * 2;
        final spd = 0.18 + _rng.nextDouble() * 0.4;
        thrusters.add(
          _ArcadeSpark(
            x: birdX,
            y: birdY,
            vx: math.cos(a) * spd,
            vy: math.sin(a) * spd,
            color: i.isEven ? pColor : ArcadeColors.coral,
            life: 0.5,
            maxLife: 0.5,
            radius: 3.6,
          ),
        );
      }
      if (vsBot) {
        if (botAlive) {
          _fastForwardRemainingBot();
        }
        isFinished = true;
        winnerIndex = _highestUniqueWinner(scores);
      } else if (activePlayer + 1 < playerCount) {
        activePlayer++;
        _resetFlight();
      } else {
        isFinished = true;
        winnerIndex = _highestUniqueWinner(scores);
      }
      return 'crash';
    }

    return scored ? 'score' : null;
  }
}

class _FlappyPainter extends CustomPainter {
  _FlappyPainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _FlappyEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Parallax neon grid columns
    final offset = (engine.scrollDistance * w * 0.45) % (w / 5);
    final gridPaint = Paint()
      ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.32)
      ..strokeWidth = 1;
    for (double x = -offset; x < w; x += w / 5) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }

    // Laser gates
    for (final g in engine.gates) {
      final gx = g.x * w;
      final gw = _FlappyEngine.gateWidth * w;
      final topH = (g.gapY - g.gapHeight / 2) * h;
      final botTop = (g.gapY + g.gapHeight / 2) * h;

      _drawPillar(canvas, Rect.fromLTWH(gx - gw / 2, 0, gw, topH), true);
      _drawPillar(canvas, Rect.fromLTWH(gx - gw / 2, botTop, gw, h - botTop), false);
    }

    // Bot ghost
    if (engine.vsBot && engine.botAlive) {
      final bc = Offset(_FlappyEngine.birdX * w, engine.botY * h);
      final br = _FlappyEngine.birdRadius * w;
      canvas.drawCircle(
        bc,
        br * 1.4,
        Paint()
          ..color = ArcadeColors.coral.withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawCircle(
        bc,
        br,
        Paint()..color = ArcadeColors.coral.withValues(alpha: 0.42),
      );
      canvas.drawCircle(
        bc,
        br,
        Paint()
          ..color = ArcadeColors.coral.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    // Active player drone
    if (engine.birdAlive) {
      final pColor = ArcadeColors.playerColor(engine.activePlayer);
      final bc = Offset(_FlappyEngine.birdX * w, engine.birdY * h);
      final br = _FlappyEngine.birdRadius * w;
      canvas.save();
      canvas.translate(bc.dx, bc.dy);
      canvas.rotate((engine.birdVy * 0.7).clamp(-0.5, 0.75));
      canvas.drawCircle(
        Offset.zero,
        br * 1.7,
        Paint()
          ..color = pColor.withValues(alpha: 0.34)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.drawCircle(Offset.zero, br, Paint()..color = pColor);
      canvas.drawCircle(Offset(br * 0.32, -br * 0.15), br * 0.28,
          Paint()..color = Colors.white);
      canvas.restore();
    }

    _paintSparks(canvas, size, engine.thrusters);
  }

  void _drawPillar(Canvas canvas, Rect rect, bool isTop) {
    if (rect.height <= 0) return;
    canvas.drawRect(
      rect,
      Paint()..color = ArcadeColors.coral.withValues(alpha: 0.18),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final capRect = Rect.fromLTWH(
      rect.left - 3,
      isTop ? rect.bottom - 10 : rect.top,
      rect.width + 6,
      10,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(capRect, const Radius.circular(4)),
      Paint()..color = ArcadeColors.amber,
    );
  }

  @override
  bool shouldRepaint(covariant _FlappyPainter oldDelegate) => false;
}

class FlappyScreen extends StatefulWidget {
  const FlappyScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<FlappyScreen> createState() => _FlappyScreenState();
}

class _FlappyScreenState extends State<FlappyScreen>
    with SingleTickerProviderStateMixin {
  late final _FlappyEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  late String _sessionId;
  bool _showTurnCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.flappy);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _FlappyEngine(
      vsBot: cfg.vsBot,
      playerCount: cfg.playerCount,
      difficulty: cfg.difficulty,
    );
    _engine.reset();
    _sessionId = 'flappy_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _showTurnCurtain || _engine.isFinished) return;
      if (_engine.flightStarted) _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.flappy);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (_showTurnCurtain) return;
    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'score') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {});
    } else if (event == 'crash') {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      if (_engine.isFinished) {
        _finishMatch();
      } else {
        setState(() => _showTurnCurtain = true);
      }
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.flappy,
      sessionId: _sessionId,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextVsBot: nextVsBot,
        nextPlayerCount: nextPlayerCount,
        nextDifficulty: _difficulty,
      );
      _elapsedSeconds = 0;
      _moveCount = 0;
      _sessionId = 'flappy_${DateTime.now().millisecondsSinceEpoch}';
      _showTurnCurtain = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  String _nameOf(int i) {
    if (_engine.vsBot && i == 1) return 'Bot (${_difficulty.label})';
    if (_playerNames.length > i && _playerNames[i].isNotEmpty) {
      return _playerNames[i];
    }
    return 'Player ${i + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.flappy);
    final activeColor = ArcadeColors.playerColor(_engine.activePlayer);
    final winner = _engine.winnerIndex;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.activePlayer,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' gates',
      onChangePlayerCount: _engine.vsBot
          ? null
          : (c) => _restart(nextPlayerCount: c),
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot
              ? (_engine.botAlive
                  ? 'Tap to flap! Coral ghost = live Bot (${_difficulty.label})'
                  : 'Bot ghost crashed at ${_engine.scores[1]}! Beat ${_engine.scores[1]}!')
              : 'Tap anywhere to flap through laser gates',
      isFinished: _engine.isFinished,
      winnerIndex: winner,
      victorySummary: winner == null
          ? 'Tied flight score at ${_engine.scores[0]} gates!'
          : '${_nameOf(winner)} wins with ${_engine.scores[winner]} gates cleared!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Container(
              decoration: _neonBoardDecoration(activeColor),
              clipBehavior: Clip.antiAlias,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  if (_showTurnCurtain || _engine.isFinished) return;
                  _moveCount++;
                  _engine.flap();
                  ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _repaint.value++;
                  if (_engine.flightStarted) setState(() {});
                },
                child: CustomPaint(
                  painter: _FlappyPainter(engine: _engine, repaint: _repaint),
                ),
              ),
            ),
            if (!_engine.flightStarted && !_showTurnCurtain && !_engine.isFinished)
              IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: activeColor.withValues(alpha: 0.6)),
                    ),
                    child: Text(
                      'TAP TO LAUNCH',
                      style: TextStyle(
                        color: activeColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ),
            if (_showTurnCurtain && !_engine.isFinished)
              Positioned.fill(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: PassDeviceCurtain(
                      playerName: _nameOf(_engine.activePlayer),
                      playerColor: activeColor,
                      prompt:
                          'Target to beat: ${_engine.scores.reduce(math.max)} gates',
                      buttonLabel: 'READY TO FLY',
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onReveal: () {
                        ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                        setState(() => _showTurnCurtain = false);
                      },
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

// =============================================================================
// 5. BRICK / ORB SHOOTER SCREEN (GameId.brickShooter)
// =============================================================================

class _FallingOrb {
  _FallingOrb({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.colorIndex,
  });

  double x;
  double y;
  double vx;
  double vy;
  int colorIndex;
}

class _BrickShooterEngine {
  _BrickShooterEngine({required this.vsBot, required this.difficulty});

  static const int rows = 11;
  static const int cols = 8;
  static const int maxShotsTotal = 32;
  static const double launcherX = 0.5;
  static const double launcherY = 0.92;
  static const List<Color> orbPalette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
  ];

  bool vsBot;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  late List<List<int>> grid; // -1 = empty, 0..4 = color
  int ceilingOffset = 0;

  double aimAngle = 0.0; // 0 = straight up, radians [-1.32, +1.32]
  int currentOrbColor = 0;
  int nextOrbColor = 1;

  bool firing = false;
  double shotX = launcherX;
  double shotY = launcherY;
  double shotVx = 0.0;
  double shotVy = 0.0;

  int activePlayer = 0;
  List<int> scores = <int>[0, 0];
  int shotsTaken = 0;
  bool isFinished = false;
  int? winnerIndex;
  String endReason = '';
  double botThinkDelay = 0.0;

  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];
  final List<_FallingOrb> fallingOrbs = <_FallingOrb>[];
  final List<_ArcadeFloatingText> floatingTexts = <_ArcadeFloatingText>[];

  double get orbRadius => 1.0 / (cols * 2 + 1);

  int colsInRow(int r) => r.isOdd ? cols - 1 : cols;

  Offset cellCenter(int r, int c) {
    final rad = orbRadius;
    final rowOffset = r.isOdd ? rad : 0.0;
    final x = rad * 1.5 + rowOffset + c * rad * 2.0;
    final y = 0.06 + (r + ceilingOffset) * rad * 1.74;
    return Offset(x, y);
  }

  void reset({bool? nextVsBot, BotDifficulty? nextDifficulty}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    grid = List<List<int>>.generate(
      rows,
      (r) => List<int>.filled(colsInRow(r), -1),
    );
    for (int r = 0; r < 5; r++) {
      for (int c = 0; c < colsInRow(r); c++) {
        // Cluster adjacent colors slightly for juicy matches
        if (c > 0 && _rng.nextDouble() < 0.42) {
          grid[r][c] = grid[r][c - 1];
        } else {
          grid[r][c] = _rng.nextInt(orbPalette.length);
        }
      }
    }
    ceilingOffset = 0;
    aimAngle = 0.0;
    firing = false;
    activePlayer = 0;
    scores = <int>[0, 0];
    shotsTaken = 0;
    isFinished = false;
    winnerIndex = null;
    endReason = '';
    botThinkDelay = 0.55;
    sparks.clear();
    fallingOrbs.clear();
    floatingTexts.clear();
    currentOrbColor = _pickAvailableColor();
    nextOrbColor = _pickAvailableColor();
  }

  int _pickAvailableColor() {
    final present = <int>{};
    for (final row in grid) {
      for (final cell in row) {
        if (cell >= 0) present.add(cell);
      }
    }
    if (present.isEmpty) return _rng.nextInt(orbPalette.length);
    final list = present.toList();
    return list[_rng.nextInt(list.length)];
  }

  void setAimFromPoint(Offset normPos) {
    if (firing || isFinished) return;
    final dx = normPos.dx - launcherX;
    final dy = (launcherY - normPos.dy).clamp(0.08, 1.0);
    aimAngle = math.atan2(dx, dy).clamp(-1.30, 1.30);
  }

  void fire() {
    if (firing || isFinished) return;
    firing = true;
    shotX = launcherX;
    shotY = launcherY;
    const speed = 1.48;
    shotVx = math.sin(aimAngle) * speed;
    shotVy = -math.cos(aimAngle) * speed;
  }

  List<math.Point<int>> _neighbors(int r, int c) {
    final res = <math.Point<int>>[];
    final even = r.isEven;
    final offsets = even
        ? const <List<int>>[
            <int>[0, -1],
            <int>[0, 1],
            <int>[-1, -1],
            <int>[-1, 0],
            <int>[1, -1],
            <int>[1, 0],
          ]
        : const <List<int>>[
            <int>[0, -1],
            <int>[0, 1],
            <int>[-1, 0],
            <int>[-1, 1],
            <int>[1, 0],
            <int>[1, 1],
          ];
    for (final o in offsets) {
      final nr = r + o[0];
      final nc = c + o[1];
      if (nr >= 0 && nr < rows && nc >= 0 && nc < colsInRow(nr)) {
        res.add(math.Point<int>(nr, nc));
      }
    }
    return res;
  }

  math.Point<int> _nearestEmptyCell(double x, double y) {
    math.Point<int> best = const math.Point<int>(0, 0);
    double bestDist = double.infinity;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < colsInRow(r); c++) {
        if (grid[r][c] != -1) continue;
        final pos = cellCenter(r, c);
        final d = (pos.dx - x) * (pos.dx - x) + (pos.dy - y) * (pos.dy - y);
        if (d < bestDist) {
          bestDist = d;
          best = math.Point<int>(r, c);
        }
      }
    }
    return best;
  }

  List<math.Point<int>> _bfsSameColor(int sr, int sc, int color) {
    final visited = <math.Point<int>>{math.Point<int>(sr, sc)};
    final q = Queue<math.Point<int>>()..add(math.Point<int>(sr, sc));
    final cluster = <math.Point<int>>[];
    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      cluster.add(cur);
      for (final n in _neighbors(cur.x, cur.y)) {
        if (grid[n.x][n.y] == color && visited.add(n)) {
          q.add(n);
        }
      }
    }
    return cluster;
  }

  List<math.Point<int>> _findFloatingOrbs() {
    final anchored = <math.Point<int>>{};
    final q = Queue<math.Point<int>>();
    for (int c = 0; c < colsInRow(0); c++) {
      if (grid[0][c] >= 0) {
        final p = math.Point<int>(0, c);
        anchored.add(p);
        q.add(p);
      }
    }
    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      for (final n in _neighbors(cur.x, cur.y)) {
        if (grid[n.x][n.y] >= 0 && anchored.add(n)) {
          q.add(n);
        }
      }
    }
    final floating = <math.Point<int>>[];
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < colsInRow(r); c++) {
        final p = math.Point<int>(r, c);
        if (grid[r][c] >= 0 && !anchored.contains(p)) {
          floating.add(p);
        }
      }
    }
    return floating;
  }

  /// Simulates trajectory for AI & returns best angle.
  double _chooseBotAngle() {
    if (difficulty == BotDifficulty.easy) {
      return (_rng.nextDouble() * 1.8 - 0.9).clamp(-1.25, 1.25);
    }

    final stepDeg = difficulty == BotDifficulty.superHard ? 2.0 : 5.0;
    double bestAngle = 0.0;
    int bestEval = -99999;

    for (double deg = -72.0; deg <= 72.0; deg += stepDeg) {
      final ang = deg * math.pi / 180.0;
      double x = launcherX;
      double y = launcherY;
      double vx = math.sin(ang) * 0.032;
      double vy = -math.cos(ang) * 0.032;
      final rad = orbRadius;
      bool hit = false;

      for (int step = 0; step < 90; step++) {
        x += vx;
        y += vy;
        if (x < rad) {
          x = rad;
          vx = vx.abs();
        } else if (x > 1.0 - rad) {
          x = 1.0 - rad;
          vx = -vx.abs();
        }
        if (y <= 0.06 + ceilingOffset * rad * 1.74 + rad * 0.6) {
          hit = true;
          break;
        }
        for (int r = 0; r < rows; r++) {
          for (int c = 0; c < colsInRow(r); c++) {
            if (grid[r][c] == -1) continue;
            final center = cellCenter(r, c);
            final distSq =
                (center.dx - x) * (center.dx - x) + (center.dy - y) * (center.dy - y);
            if (distSq <= (rad * 1.85) * (rad * 1.85)) {
              hit = true;
              break;
            }
          }
          if (hit) break;
        }
        if (hit) break;
      }

      if (!hit) continue;
      final cell = _nearestEmptyCell(x, y);
      grid[cell.x][cell.y] = currentOrbColor;
      final cluster = _bfsSameColor(cell.x, cell.y, currentOrbColor);
      int eval = 0;
      if (cluster.length >= 3) {
        final saved = <math.Point<int>, int>{};
        for (final p in cluster) {
          saved[p] = grid[p.x][p.y];
          grid[p.x][p.y] = -1;
        }
        final drops = difficulty == BotDifficulty.superHard
            ? _findFloatingOrbs().length
            : 0;
        for (final e in saved.entries) {
          grid[e.key.x][e.key.y] = e.value;
        }
        eval = cluster.length * 14 + drops * 28;
      } else {
        // Adjacency bonus to matching color
        int adj = 0;
        for (final n in _neighbors(cell.x, cell.y)) {
          if (grid[n.x][n.y] == currentOrbColor) adj++;
        }
        eval = adj * 6 - cell.x;
      }
      grid[cell.x][cell.y] = -1;

      if (eval > bestEval) {
        bestEval = eval;
        bestAngle = ang;
      }
    }
    return bestAngle;
  }

  /// Returns 'pop', 'snap', 'win', or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    _updateFloatingTexts(floatingTexts, dt);
    for (int i = fallingOrbs.length - 1; i >= 0; i--) {
      final f = fallingOrbs[i];
      f.vy += 1.6 * dt;
      f.x += f.vx * dt;
      f.y += f.vy * dt;
      if (f.y > 1.05) {
        fallingOrbs.removeAt(i);
      }
    }

    if (isFinished) return null;

    if (vsBot && activePlayer == 1 && !firing) {
      botThinkDelay -= dt;
      if (botThinkDelay <= 0) {
        aimAngle = _chooseBotAngle();
        fire();
      }
      return null;
    }

    if (!firing) return null;

    shotX += shotVx * dt;
    shotY += shotVy * dt;

    final rad = orbRadius;
    if (shotX - rad <= 0) {
      shotX = rad;
      shotVx = shotVx.abs();
    } else if (shotX + rad >= 1.0) {
      shotX = 1.0 - rad;
      shotVx = -shotVx.abs();
    }

    bool collided = shotY <= 0.06 + ceilingOffset * rad * 1.74 + rad * 0.5;
    if (!collided) {
      for (int r = 0; r < rows && !collided; r++) {
        for (int c = 0; c < colsInRow(r); c++) {
          if (grid[r][c] == -1) continue;
          final pos = cellCenter(r, c);
          final dSq = (pos.dx - shotX) * (pos.dx - shotX) +
              (pos.dy - shotY) * (pos.dy - shotY);
          if (dSq <= (rad * 1.88) * (rad * 1.88)) {
            collided = true;
            break;
          }
        }
      }
    }

    if (!collided) return null;

    firing = false;
    shotsTaken++;
    final snapCell = _nearestEmptyCell(shotX, shotY);
    grid[snapCell.x][snapCell.y] = currentOrbColor;
    final snapPos = cellCenter(snapCell.x, snapCell.y);

    String event = 'snap';
    final cluster = _bfsSameColor(snapCell.x, snapCell.y, currentOrbColor);
    if (cluster.length >= 3) {
      final poppedColor = orbPalette[currentOrbColor];
      for (final p in cluster) {
        grid[p.x][p.y] = -1;
        final cp = cellCenter(p.x, p.y);
        for (int k = 0; k < 6; k++) {
          final a = _rng.nextDouble() * math.pi * 2;
          sparks.add(
            _ArcadeSpark(
              x: cp.dx,
              y: cp.dy,
              vx: math.cos(a) * 0.25,
              vy: math.sin(a) * 0.25,
              color: poppedColor,
              life: 0.4,
              maxLife: 0.4,
            ),
          );
        }
      }
      int pts = cluster.length * 10;

      final floating = _findFloatingOrbs();
      for (final f in floating) {
        final colIdx = grid[f.x][f.y];
        grid[f.x][f.y] = -1;
        final fp = cellCenter(f.x, f.y);
        fallingOrbs.add(
          _FallingOrb(
            x: fp.dx,
            y: fp.dy,
            vx: (_rng.nextDouble() - 0.5) * 0.18,
            vy: -0.1,
            colorIndex: colIdx,
          ),
        );
      }
      pts += floating.length * 20;
      scores[activePlayer] += pts;
      floatingTexts.add(
        _ArcadeFloatingText(
          x: snapPos.dx,
          y: snapPos.dy,
          text: floating.isNotEmpty
              ? '+$pts (${floating.length} DROP!)'
              : '+$pts',
          color: poppedColor,
        ),
      );
      event = 'pop';
    }

    // Check clear or danger line or shot limit
    bool anyLeft = false;
    bool overflow = false;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < colsInRow(r); c++) {
        if (grid[r][c] >= 0) {
          anyLeft = true;
          if (cellCenter(r, c).dy > 0.80) {
            overflow = true;
          }
        }
      }
    }

    if (!anyLeft) {
      scores[activePlayer] += 60;
      isFinished = true;
      winnerIndex = _highestUniqueWinner(scores);
      endReason = 'Cluster cleared (+60 bonus)! Final score ${scores[0]}–${scores[1]}';
      return 'win';
    }

    if (overflow) {
      isFinished = true;
      winnerIndex = _highestUniqueWinner(scores);
      endReason = 'Orbs reached the danger line! Final score ${scores[0]}–${scores[1]}';
      return 'win';
    }

    if (shotsTaken >= maxShotsTotal) {
      isFinished = true;
      winnerIndex = _highestUniqueWinner(scores);
      endReason = 'All $maxShotsTotal shots fired! Final score ${scores[0]}–${scores[1]}';
      return 'win';
    }

    if (shotsTaken % 6 == 0) {
      ceilingOffset++;
    }

    currentOrbColor = nextOrbColor;
    nextOrbColor = _pickAvailableColor();
    activePlayer = 1 - activePlayer;
    botThinkDelay = 0.55;
    return event;
  }
}

class _BrickShooterPainter extends CustomPainter {
  _BrickShooterPainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _BrickShooterEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = engine.orbRadius * w;

    // Danger line
    const dangerY = 0.80;
    canvas.drawLine(
      Offset(0, dangerY * h),
      Offset(w, dangerY * h),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.45)
        ..strokeWidth = 1.5,
    );

    // Ceiling bar
    final ceilY = (0.06 + engine.ceilingOffset * engine.orbRadius * 1.74 - engine.orbRadius) * h;
    canvas.drawLine(
      Offset(0, ceilY.clamp(0.0, h)),
      Offset(w, ceilY.clamp(0.0, h)),
      Paint()
        ..color = ArcadeColors.violet.withValues(alpha: 0.65)
        ..strokeWidth = 3,
    );

    // Grid orbs
    for (int row = 0; row < _BrickShooterEngine.rows; row++) {
      for (int col = 0; col < engine.colsInRow(row); col++) {
        final cIdx = engine.grid[row][col];
        if (cIdx < 0) continue;
        final pos = engine.cellCenter(row, col);
        _drawOrb(
          canvas,
          Offset(pos.dx * w, pos.dy * h),
          r * 0.94,
          _BrickShooterEngine.orbPalette[cIdx],
        );
      }
    }

    // Falling orbs
    for (final f in engine.fallingOrbs) {
      _drawOrb(
        canvas,
        Offset(f.x * w, f.y * h),
        r * 0.9,
        _BrickShooterEngine.orbPalette[f.colorIndex],
      );
    }

    // Dotted aim trajectory preview with wall bank
    if (!engine.firing && !engine.isFinished) {
      double px = _BrickShooterEngine.launcherX;
      double py = _BrickShooterEngine.launcherY;
      double vx = math.sin(engine.aimAngle) * 0.025;
      double vy = -math.cos(engine.aimAngle) * 0.025;
      final previewColor =
          _BrickShooterEngine.orbPalette[engine.currentOrbColor];
      for (int i = 0; i < 22; i++) {
        px += vx;
        py += vy;
        if (px < engine.orbRadius) {
          px = engine.orbRadius;
          vx = vx.abs();
        } else if (px > 1.0 - engine.orbRadius) {
          px = 1.0 - engine.orbRadius;
          vx = -vx.abs();
        }
        if (py < 0.06) break;
        canvas.drawCircle(
          Offset(px * w, py * h),
          2.6,
          Paint()..color = previewColor.withValues(alpha: 0.72 * (1 - i / 24)),
        );
      }
    }

    // Launcher base + cannon
    final lx = _BrickShooterEngine.launcherX * w;
    final ly = _BrickShooterEngine.launcherY * h;
    final activeColor = ArcadeColors.playerColor(engine.activePlayer);
    canvas.drawCircle(
      Offset(lx, ly),
      r * 1.45,
      Paint()
        ..color = activeColor.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    if (engine.firing) {
      _drawOrb(
        canvas,
        Offset(engine.shotX * w, engine.shotY * h),
        r * 0.94,
        _BrickShooterEngine.orbPalette[engine.currentOrbColor],
      );
    } else {
      _drawOrb(
        canvas,
        Offset(lx, ly),
        r * 0.94,
        _BrickShooterEngine.orbPalette[engine.currentOrbColor],
      );
    }

    // Next orb preview
    _drawOrb(
      canvas,
      Offset(lx + r * 3.1, ly + r * 0.35),
      r * 0.65,
      _BrickShooterEngine.orbPalette[engine.nextOrbColor],
    );

    _paintSparks(canvas, size, engine.sparks);
    _paintFloatingTexts(canvas, size, engine.floatingTexts);
  }

  void _drawOrb(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(
      c,
      r * 1.18,
      Paint()..color = color.withValues(alpha: 0.25),
    );
    canvas.drawCircle(c, r, Paint()..color = color);
    canvas.drawCircle(
      c - Offset(r * 0.28, r * 0.28),
      r * 0.32,
      Paint()..color = Colors.white.withValues(alpha: 0.65),
    );
  }

  @override
  bool shouldRepaint(covariant _BrickShooterPainter oldDelegate) => false;
}

class BrickShooterScreen extends StatefulWidget {
  const BrickShooterScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<BrickShooterScreen> createState() => _BrickShooterScreenState();
}

class _BrickShooterScreenState extends State<BrickShooterScreen>
    with SingleTickerProviderStateMixin {
  late final _BrickShooterEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  late String _sessionId;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.brickShooter);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _BrickShooterEngine(vsBot: cfg.vsBot, difficulty: cfg.difficulty);
    _engine.reset();
    _sessionId = 'orb_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.brickShooter);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'pop') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      setState(() {});
    } else if (event == 'snap') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {});
    } else if (event == 'win') {
      _finishMatch();
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.brickShooter,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _engine.shotsTaken,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot, nextDifficulty: _difficulty);
      _elapsedSeconds = 0;
      _sessionId = 'orb_${DateTime.now().millisecondsSinceEpoch}';
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  void _aimAt(Offset local, Size size) {
    if (_engine.vsBot && _engine.activePlayer == 1) return;
    _engine.setAimFromPoint(
      Offset(local.dx / size.width, local.dy / size.height),
    );
    _repaint.value++;
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.brickShooter);
    final activeColor = ArcadeColors.playerColor(_engine.activePlayer);
    final shotsLeft = _BrickShooterEngine.maxShotsTotal - _engine.shotsTaken;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.activePlayer,
      playerCount: 2,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot && _engine.activePlayer == 1
              ? 'Bot (${_difficulty.label}) is lining up a bank shot...'
              : 'Drag/tap to aim & release to fire · $shotsLeft shots remaining',
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.endReason,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.shotsTaken,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return Container(
              decoration: _neonBoardDecoration(activeColor),
              clipBehavior: Clip.antiAlias,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  if (_engine.vsBot && _engine.activePlayer == 1) return;
                  if (_engine.firing || _engine.isFinished) return;
                  _aimAt(d.localPosition, size);
                  ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
                  _engine.fire();
                  _repaint.value++;
                },
                onPanStart: (d) => _aimAt(d.localPosition, size),
                onPanUpdate: (d) => _aimAt(d.localPosition, size),
                onPanEnd: (_) {
                  if (_engine.vsBot && _engine.activePlayer == 1) return;
                  if (_engine.firing || _engine.isFinished) return;
                  ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
                  _engine.fire();
                  _repaint.value++;
                },
                child: CustomPaint(
                  painter: _BrickShooterPainter(
                    engine: _engine,
                    repaint: _repaint,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// =============================================================================
// 6. REACTION TEST SCREEN (GameId.reactionTest)
// =============================================================================

enum _ReflexPhase { idle, waiting, go, roundResult }

class ReactionTestScreen extends StatefulWidget {
  const ReactionTestScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<ReactionTestScreen> createState() => _ReactionTestScreenState();
}

class _ReactionTestScreenState extends State<ReactionTestScreen> {
  static const int _winTarget = 3; // Best of 5 (first to 3 wins)

  final math.Random _rng = math.Random();
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _goTimer;
  Timer? _botTimer;
  Timer? _nextRoundTimer;
  Timer? _clockTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  _ReflexPhase _phase = _ReflexPhase.idle;
  List<int> _scores = <int>[0, 0];
  int _roundNumber = 1;
  int? _roundWinner;
  int? _lastReactionMs;
  bool _falseStart = false;
  bool _isFinished = false;
  int? _matchWinner;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;
  int _elapsedSeconds = 0;
  late String _sessionId;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.reactionTest);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _sessionId = 'reflex_${DateTime.now().millisecondsSinceEpoch}';
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _ReflexPhase.idle || _isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.reactionTest);
  }

  @override
  void dispose() {
    _goTimer?.cancel();
    _botTimer?.cancel();
    _nextRoundTimer?.cancel();
    _clockTimer?.cancel();
    _stopwatch.stop();
    super.dispose();
  }

  void _startRound() {
    if (_isFinished) return;
    _goTimer?.cancel();
    _botTimer?.cancel();
    _nextRoundTimer?.cancel();
    _stopwatch.reset();

    setState(() {
      _phase = _ReflexPhase.waiting;
      _roundWinner = null;
      _lastReactionMs = null;
      _falseStart = false;
    });

    final waitMs = 1500 + _rng.nextInt(2501); // 1.5s – 4.0s
    _goTimer = Timer(Duration(milliseconds: waitMs), () {
      if (!mounted || _phase != _ReflexPhase.waiting) return;
      _stopwatch
        ..reset()
        ..start();
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      setState(() => _phase = _ReflexPhase.go);

      if (_vsBot) {
        final botMs = _botReactionMs();
        _botTimer = Timer(Duration(milliseconds: botMs), () {
          if (!mounted || _phase != _ReflexPhase.go) return;
          _resolveTap(1, forcedMs: botMs);
        });
      }
    });
  }

  int _botReactionMs() {
    switch (_difficulty) {
      case BotDifficulty.easy:
        return 390 + _rng.nextInt(70); // ~420ms
      case BotDifficulty.hard:
        return 235 + _rng.nextInt(55); // ~260ms
      case BotDifficulty.superHard:
        return 155 + _rng.nextInt(40); // ~175ms
    }
  }

  void _onZoneTap(int playerIndex) {
    if (_isFinished) return;
    if (_vsBot && playerIndex != 0) return;

    if (_phase == _ReflexPhase.idle) {
      _startRound();
      return;
    }

    if (_phase == _ReflexPhase.waiting) {
      // False start! Opponent gets point
      _goTimer?.cancel();
      _botTimer?.cancel();
      final opp = 1 - playerIndex;
      _scores[opp]++;
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _phase = _ReflexPhase.roundResult;
        _falseStart = true;
        _roundWinner = opp;
        _lastReactionMs = null;
      });
      _afterRound();
      return;
    }

    if (_phase == _ReflexPhase.go) {
      _resolveTap(playerIndex);
    }
  }

  void _resolveTap(int playerIndex, {int? forcedMs}) {
    _botTimer?.cancel();
    _stopwatch.stop();
    final ms = forcedMs ?? _stopwatch.elapsedMilliseconds;
    _scores[playerIndex]++;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _phase = _ReflexPhase.roundResult;
      _falseStart = false;
      _roundWinner = playerIndex;
      _lastReactionMs = ms;
    });
    _afterRound();
  }

  void _afterRound() {
    if (_scores[0] >= _winTarget || _scores[1] >= _winTarget) {
      _isFinished = true;
      _matchWinner = _scores[0] > _scores[1] ? 0 : 1;
      _recordMatch();
      return;
    }

    _nextRoundTimer?.cancel();
    _nextRoundTimer = Timer(const Duration(milliseconds: 1450), () {
      if (!mounted || _isFinished) return;
      _roundNumber++;
      _startRound();
    });
  }

  Future<void> _recordMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeAudioService.instance.playSfx(
      _vsBot && _matchWinner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.reactionTest,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _roundNumber,
      scores: List<int>.from(_scores),
      winnerIndex: _matchWinner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot}) {
    _goTimer?.cancel();
    _botTimer?.cancel();
    _nextRoundTimer?.cancel();
    _stopwatch.stop();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _scores = <int>[0, 0];
      _roundNumber = 1;
      _phase = _ReflexPhase.idle;
      _roundWinner = null;
      _lastReactionMs = null;
      _falseStart = false;
      _isFinished = false;
      _matchWinner = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _elapsedSeconds = 0;
      _sessionId = 'reflex_${DateTime.now().millisecondsSinceEpoch}';
    });
  }

  String _nameOf(int i) {
    if (_vsBot && i == 1) return 'Bot (${_difficulty.label})';
    if (_playerNames.length > i && _playerNames[i].isNotEmpty) {
      return _playerNames[i];
    }
    return 'Player ${i + 1}';
  }

  Widget _buildReflexZone({
    required int playerIndex,
    required bool inverted,
  }) {
    final pColor = ArcadeColors.playerColor(playerIndex);
    Color bg;
    Color border;
    String title;
    String sub;

    switch (_phase) {
      case _ReflexPhase.idle:
        bg = pColor.withValues(alpha: 0.12);
        border = pColor.withValues(alpha: 0.55);
        title = (_vsBot && playerIndex == 1)
            ? 'BOT (${_difficulty.label.toUpperCase()})'
            : '${_nameOf(playerIndex).toUpperCase()} ZONE';
        sub = (_vsBot && playerIndex == 1)
            ? 'Calibrated reflex ~${playerIndex == 1 ? (_difficulty == BotDifficulty.easy ? 420 : _difficulty == BotDifficulty.hard ? 260 : 175) : 0}ms'
            : 'Tap to begin Round $_roundNumber';
      case _ReflexPhase.waiting:
        bg = ArcadeColors.coral.withValues(alpha: 0.24);
        border = ArcadeColors.coral;
        title = 'WAIT FOR GREEN...';
        sub = (_vsBot && playerIndex == 1)
            ? 'Bot locked on trigger'
            : 'Do NOT tap early!';
      case _ReflexPhase.go:
        bg = ArcadeColors.emerald.withValues(alpha: 0.86);
        border = Colors.white;
        title = 'TAP NOW!';
        sub = 'GO! GO! GO!';
      case _ReflexPhase.roundResult:
        final won = _roundWinner == playerIndex;
        bg = (won ? ArcadeColors.emerald : ArcadeColors.coral)
            .withValues(alpha: 0.22);
        border = won ? ArcadeColors.emerald : ArcadeColors.coral;
        if (_falseStart) {
          title = won ? '+1 OPPONENT FALSE START!' : 'FALSE START!';
          sub = won ? 'Next round starting...' : 'Too early — stay steady!';
        } else {
          title = won ? 'ROUND WON! (${_lastReactionMs ?? 0} ms)' : 'TOO SLOW!';
          sub = won ? '+1 point' : 'Winner reacted in ${_lastReactionMs ?? 0} ms';
        }
    }

    final textColor =
        _phase == _ReflexPhase.go ? ArcadeColors.bgDeep : ArcadeColors.textPrimary;

    final content = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _onZoneTap(playerIndex),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        width: double.infinity,
        height: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textColor,
                fontSize: 20,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _phase == _ReflexPhase.go
                    ? ArcadeColors.bgDeep.withValues(alpha: 0.85)
                    : ArcadeColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );

    if (!inverted) return content;
    return Transform.rotate(angle: math.pi, child: content);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.reactionTest);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _roundWinner ?? 0,
      playerCount: 2,
      scores: _scores,
      vsBot: _vsBot,
      scoreUnit: ' / $_winTarget',
      statusBanner: _isFinished
          ? null
          : 'Round $_roundNumber · Best of 5 (First to $_winTarget) · Green = TAP!',
      isFinished: _isFinished,
      winnerIndex: _matchWinner,
      victorySummary: _matchWinner == null
          ? 'Match tied!'
          : '${_nameOf(_matchWinner!)} wins Best of 5 (${_scores[0]}–${_scores[1]})!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _roundNumber,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: _neonBoardDecoration(ArcadeColors.emerald),
          child: Column(
            children: <Widget>[
              Expanded(
                child: _buildReflexZone(playerIndex: 1, inverted: !_vsBot),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      'ROUND $_roundNumber · FIRST TO $_winTarget',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _buildReflexZone(playerIndex: 0, inverted: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 7. WHACK-A-MOLE SCREEN (GameId.whackAMole)
// =============================================================================

enum _MoleType {
  cyan(1, ArcadeColors.cyan),
  golden(3, ArcadeColors.amber),
  bomb(-3, ArcadeColors.coral);

  const _MoleType(this.points, this.color);
  final int points;
  final Color color;
}

class _MoleSlot {
  _MoleType? type;
  double pop = 0.0; // 0..1
  double timeLeft = 0.0;
  double maxTime = 1.0;
  bool whacked = false;
  double whackFlash = 0.0;
}

class _WhackAMoleEngine {
  _WhackAMoleEngine({
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
  });

  static const int rows = 4;
  static const int cols = 3;
  static const double roundDuration = 20.0;

  bool vsBot;
  int playerCount;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  late List<_MoleSlot> slots;
  List<int> scores = <int>[0, 0];
  int activePlayer = 0;
  double timeLeft = roundDuration;
  double spawnCooldown = 0.3;
  double botTapCooldown = 0.4;
  bool roundActive = false;
  bool isFinished = false;
  int? winnerIndex;

  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];
  final List<_ArcadeFloatingText> floatingTexts = <_ArcadeFloatingText>[];

  void reset({
    bool? nextVsBot,
    int? nextPlayerCount,
    BotDifficulty? nextDifficulty,
  }) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextPlayerCount != null) playerCount = nextPlayerCount;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    scores = List<int>.filled(vsBot ? 2 : playerCount, 0);
    activePlayer = 0;
    isFinished = false;
    winnerIndex = null;
    _resetRound();
  }

  void _resetRound() {
    slots = List<_MoleSlot>.generate(rows * cols, (_) => _MoleSlot());
    timeLeft = roundDuration;
    spawnCooldown = 0.25;
    botTapCooldown = 0.45;
    roundActive = false;
    sparks.clear();
    floatingTexts.clear();
  }

  void _spawnMole() {
    final empty = <int>[];
    for (int i = 0; i < slots.length; i++) {
      if (slots[i].type == null && slots[i].pop <= 0.05) empty.add(i);
    }
    if (empty.isEmpty) return;
    final idx = empty[_rng.nextInt(empty.length)];
    final roll = _rng.nextDouble();
    final _MoleType type;
    final double life;
    if (roll < 0.19) {
      type = _MoleType.bomb;
      life = 1.05 + _rng.nextDouble() * 0.35;
    } else if (roll < 0.40) {
      type = _MoleType.golden;
      life = 0.72 + _rng.nextDouble() * 0.22;
    } else {
      type = _MoleType.cyan;
      life = 1.05 + _rng.nextDouble() * 0.35;
    }
    slots[idx]
      ..type = type
      ..pop = 0.01
      ..timeLeft = life
      ..maxTime = life
      ..whacked = false
      ..whackFlash = 0.0;
  }

  /// Returns points delta if a mole was hit, else null.
  int? whackCell(int index) {
    if (!roundActive || isFinished || index < 0 || index >= slots.length) {
      return null;
    }
    final slot = slots[index];
    if (slot.type == null || slot.whacked || slot.pop < 0.18) return null;

    final type = slot.type!;
    slot.whacked = true;
    slot.whackFlash = 0.25;
    slot.timeLeft = 0.0;

    scores[activePlayer] = math.max(0, scores[activePlayer] + type.points);

    final c = index % cols;
    final r = index ~/ cols;
    final cx = (c + 0.5) / cols;
    final cy = (r + 0.5) / rows;
    for (int i = 0; i < 10; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      sparks.add(
        _ArcadeSpark(
          x: cx,
          y: cy,
          vx: math.cos(a) * 0.26,
          vy: math.sin(a) * 0.26,
          color: type.color,
          life: 0.36,
          maxLife: 0.36,
        ),
      );
    }
    floatingTexts.add(
      _ArcadeFloatingText(
        x: cx,
        y: cy,
        text: type.points > 0 ? '+${type.points}' : '${type.points}',
        color: type.color,
      ),
    );
    return type.points;
  }

  void _updateBot(double dt) {
    botTapCooldown -= dt;
    if (botTapCooldown > 0) return;

    int? targetIdx;
    double interval;
    double bombChance;
    switch (difficulty) {
      case BotDifficulty.easy:
        interval = 0.62 + _rng.nextDouble() * 0.22;
        bombChance = 0.14;
      case BotDifficulty.hard:
        interval = 0.38 + _rng.nextDouble() * 0.12;
        bombChance = 0.03;
      case BotDifficulty.superHard:
        interval = 0.24 + _rng.nextDouble() * 0.07;
        bombChance = 0.0;
    }

    final valid = <int>[];
    final golds = <int>[];
    final bombs = <int>[];
    for (int i = 0; i < slots.length; i++) {
      final s = slots[i];
      if (s.type != null && !s.whacked && s.pop > 0.32) {
        if (s.type == _MoleType.bomb) {
          bombs.add(i);
        } else if (s.type == _MoleType.golden) {
          golds.add(i);
        } else {
          valid.add(i);
        }
      }
    }

    if (_rng.nextDouble() < bombChance && bombs.isNotEmpty) {
      targetIdx = bombs[_rng.nextInt(bombs.length)];
    } else if (golds.isNotEmpty && difficulty != BotDifficulty.easy) {
      targetIdx = golds[_rng.nextInt(golds.length)];
    } else if (valid.isNotEmpty) {
      targetIdx = valid[_rng.nextInt(valid.length)];
    } else if (golds.isNotEmpty) {
      targetIdx = golds[_rng.nextInt(golds.length)];
    }

    if (targetIdx != null) {
      whackCell(targetIdx);
      botTapCooldown = interval;
    } else {
      botTapCooldown = 0.12;
    }
  }

  /// Returns 'roundEnd' or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    _updateFloatingTexts(floatingTexts, dt);
    if (!roundActive || isFinished) return null;

    timeLeft = (timeLeft - dt).clamp(0.0, roundDuration);

    spawnCooldown -= dt;
    if (spawnCooldown <= 0) {
      _spawnMole();
      if (_rng.nextDouble() < 0.38) _spawnMole();
      spawnCooldown = 0.42 + _rng.nextDouble() * 0.28;
    }

    for (final s in slots) {
      if (s.whackFlash > 0) s.whackFlash = math.max(0, s.whackFlash - dt);
      if (s.type != null && !s.whacked) {
        s.timeLeft -= dt;
        if (s.timeLeft > 0) {
          s.pop = (s.pop + dt * 6.5).clamp(0.0, 1.0);
        } else {
          s.pop = (s.pop - dt * 6.5).clamp(0.0, 1.0);
          if (s.pop <= 0) s.type = null;
        }
      } else {
        s.pop = (s.pop - dt * 8.0).clamp(0.0, 1.0);
        if (s.pop <= 0) s.type = null;
      }
    }

    if (vsBot && activePlayer == 1) {
      _updateBot(dt);
    }

    if (timeLeft <= 0) {
      roundActive = false;
      final total = vsBot ? 2 : playerCount;
      if (activePlayer + 1 < total) {
        activePlayer++;
        _resetRound();
      } else {
        isFinished = true;
        winnerIndex = _highestUniqueWinner(scores);
      }
      return 'roundEnd';
    }
    return null;
  }
}

class _WhackAMolePainter extends CustomPainter {
  _WhackAMolePainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _WhackAMoleEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / _WhackAMoleEngine.cols;
    final ch = size.height / _WhackAMoleEngine.rows;

    for (int i = 0; i < engine.slots.length; i++) {
      final slot = engine.slots[i];
      final c = i % _WhackAMoleEngine.cols;
      final r = i ~/ _WhackAMoleEngine.cols;
      final center = Offset((c + 0.5) * cw, (r + 0.5) * ch);
      final podR = math.min(cw, ch) * 0.36;

      // Pod socket
      canvas.drawCircle(
        center,
        podR,
        Paint()..color = ArcadeColors.bgElevated,
      );
      canvas.drawCircle(
        center,
        podR,
        Paint()
          ..color = ArcadeColors.borderBright.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      // Active mole
      if (slot.type != null && slot.pop > 0) {
        final type = slot.type!;
        final mr = podR * 0.78 * slot.pop;
        canvas.drawCircle(
          center,
          mr * 1.25,
          Paint()
            ..color = type.color.withValues(alpha: 0.28 * slot.pop)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawCircle(center, mr, Paint()..color = type.color);

        if (type == _MoleType.bomb) {
          final xp = Paint()
            ..color = ArcadeColors.bgDeep
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round;
          final d = mr * 0.42;
          canvas.drawLine(center + Offset(-d, -d), center + Offset(d, d), xp);
          canvas.drawLine(center + Offset(d, -d), center + Offset(-d, d), xp);
        } else {
          // Cyber visor eyes
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: center - Offset(0, mr * 0.1),
                width: mr * 1.15,
                height: mr * 0.36,
              ),
              const Radius.circular(6),
            ),
            Paint()..color = ArcadeColors.bgDeep,
          );
          if (type == _MoleType.golden) {
            canvas.drawCircle(
              center - Offset(0, mr * 0.56),
              mr * 0.22,
              Paint()..color = Colors.white,
            );
          }
        }
      }
    }

    _paintSparks(canvas, size, engine.sparks);
    _paintFloatingTexts(canvas, size, engine.floatingTexts);
  }

  @override
  bool shouldRepaint(covariant _WhackAMolePainter oldDelegate) => false;
}

class WhackAMoleScreen extends StatefulWidget {
  const WhackAMoleScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<WhackAMoleScreen> createState() => _WhackAMoleScreenState();
}

class _WhackAMoleScreenState extends State<WhackAMoleScreen>
    with SingleTickerProviderStateMixin {
  late final _WhackAMoleEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  int _lastDisplayedSec = 20;
  late String _sessionId;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.whackAMole);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _WhackAMoleEngine(
      vsBot: cfg.vsBot,
      playerCount: cfg.playerCount,
      difficulty: cfg.difficulty,
    );
    _engine.reset();
    _sessionId = 'mole_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_engine.roundActive || _engine.isFinished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.whackAMole);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final event = _engine.step(dt);
    _repaint.value++;

    final sec = _engine.timeLeft.ceil();
    if (sec != _lastDisplayedSec && _engine.roundActive) {
      _lastDisplayedSec = sec;
      if (sec <= 3 && sec > 0) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
      setState(() {});
    }

    if (event == 'roundEnd') {
      if (_engine.isFinished) {
        _finishMatch();
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        setState(() {
          if (_engine.vsBot && _engine.activePlayer == 1) {
            _engine.roundActive = true;
          }
        });
      }
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.whackAMole,
      sessionId: _sessionId,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _handlePointerDown(PointerDownEvent e, Size size) {
    if (!_engine.roundActive || _engine.isFinished) return;
    if (_engine.vsBot && _engine.activePlayer == 1) return;

    final col = ((e.localPosition.dx / size.width) * _WhackAMoleEngine.cols)
        .floor()
        .clamp(0, _WhackAMoleEngine.cols - 1);
    final row = ((e.localPosition.dy / size.height) * _WhackAMoleEngine.rows)
        .floor()
        .clamp(0, _WhackAMoleEngine.rows - 1);
    final idx = row * _WhackAMoleEngine.cols + col;
    final pts = _engine.whackCell(idx);
    if (pts != null) {
      _moveCount++;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        pts > 0 ? ArcadeSfx.score : ArcadeSfx.error,
      );
      _repaint.value++;
      setState(() {});
    }
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextVsBot: nextVsBot,
        nextPlayerCount: nextPlayerCount,
        nextDifficulty: _difficulty,
      );
      _elapsedSeconds = 0;
      _moveCount = 0;
      _lastDisplayedSec = 20;
      _sessionId = 'mole_${DateTime.now().millisecondsSinceEpoch}';
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  String _nameOf(int i) {
    if (_engine.vsBot && i == 1) return 'Bot (${_difficulty.label})';
    if (_playerNames.length > i && _playerNames[i].isNotEmpty) {
      return _playerNames[i];
    }
    return 'Player ${i + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.whackAMole);
    final activeColor = ArcadeColors.playerColor(_engine.activePlayer);
    final winner = _engine.winnerIndex;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.activePlayer,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      onChangePlayerCount: _engine.vsBot
          ? null
          : (c) => _restart(nextPlayerCount: c),
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot && _engine.activePlayer == 1
              ? 'Bot (${_difficulty.label}) blitz: ${_engine.timeLeft.ceil()}s left'
              : 'Time: ${_engine.timeLeft.ceil()}s · Cyan +1 · Gold +3 · Red Bomb -3',
      isFinished: _engine.isFinished,
      winnerIndex: winner,
      victorySummary: winner == null
          ? 'Tied at ${_engine.scores[0]} points!'
          : '${_nameOf(winner)} wins with ${_engine.scores[winner]} points!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.78,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Container(
                  decoration: _neonBoardDecoration(activeColor),
                  clipBehavior: Clip.antiAlias,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => _handlePointerDown(e, size),
                    child: CustomPaint(
                      painter: _WhackAMolePainter(
                        engine: _engine,
                        repaint: _repaint,
                      ),
                    ),
                  ),
                ),
                if (!_engine.roundActive && !_engine.isFinished)
                  Positioned.fill(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: PassDeviceCurtain(
                          playerName: _nameOf(_engine.activePlayer),
                          playerColor: activeColor,
                          prompt:
                              '20-second blitz! Tap Cyan (+1) & Gold (+3), dodge Red Bombs (-3).',
                          buttonLabel: 'START 20s BLITZ',
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onReveal: () {
                            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                            setState(() {
                              _lastDisplayedSec = 20;
                              _engine.roundActive = true;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// =============================================================================
// 8. COLOR SWITCH SCREEN (GameId.colorSwitch)
// =============================================================================

class _ColorRingObstacle {
  _ColorRingObstacle({
    required this.worldY,
    required this.radius,
    required this.angle,
    required this.angularSpeed,
    required this.switcherColor,
  });

  final double worldY; // increases upward
  final double radius;
  double angle;
  final double angularSpeed;
  bool starCollected = false;
  bool switcherCollected = false;
  final int switcherColor;
}

class _ColorSwitchEngine {
  _ColorSwitchEngine({
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
  });

  static const List<Color> palette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
  ];
  static const double gravity = -1.65;
  static const double hopImpulse = 0.66;
  static const double orbRadius = 0.025;
  static const double ringThickness = 0.036;

  bool vsBot;
  int playerCount;
  BotDifficulty difficulty;

  final math.Random _rng = math.Random();
  List<int> scores = <int>[0, 0];
  int activePlayer = 0;

  double orbY = 0.20;
  double orbVy = 0.0;
  int orbColor = 0;
  double cameraY = 0.0;
  bool flightStarted = false;
  double _botCooldown = 0.0;

  final List<_ColorRingObstacle> rings = <_ColorRingObstacle>[];
  final List<_ArcadeSpark> sparks = <_ArcadeSpark>[];
  bool isFinished = false;
  int? winnerIndex;

  void reset({
    bool? nextVsBot,
    int? nextPlayerCount,
    BotDifficulty? nextDifficulty,
  }) {
    if (nextVsBot != null) vsBot = nextVsBot;
    if (nextPlayerCount != null) playerCount = nextPlayerCount;
    if (nextDifficulty != null) difficulty = nextDifficulty;
    scores = List<int>.filled(vsBot ? 2 : playerCount, 0);
    activePlayer = 0;
    isFinished = false;
    winnerIndex = null;
    _resetTurn();
  }

  void _resetTurn() {
    orbY = 0.22;
    orbVy = 0.0;
    orbColor = _rng.nextInt(palette.length);
    cameraY = 0.0;
    flightStarted = false;
    _botCooldown = 0.0;
    sparks.clear();
    rings.clear();
    for (int i = 0; i < 4; i++) {
      _spawnRing(0.62 + i * 0.58, i);
    }
  }

  void _spawnRing(double worldY, int index) {
    final speedBase = 1.25 + index * 0.06;
    final dir = index.isEven ? 1.0 : -1.0;
    rings.add(
      _ColorRingObstacle(
        worldY: worldY,
        radius: 0.19,
        angle: _rng.nextDouble() * math.pi * 2,
        angularSpeed: speedBase.clamp(1.25, 2.75) * dir,
        switcherColor: _rng.nextInt(palette.length),
      ),
    );
  }

  void hop() {
    if (isFinished) return;
    flightStarted = true;
    orbVy = hopImpulse;
    final c = palette[orbColor];
    for (int i = 0; i < 6; i++) {
      sparks.add(
        _ArcadeSpark(
          x: 0.5 + (_rng.nextDouble() - 0.5) * 0.04,
          y: 1.0 - (orbY - cameraY),
          vx: (_rng.nextDouble() - 0.5) * 0.22,
          vy: 0.16 + _rng.nextDouble() * 0.18,
          color: c,
          life: 0.3,
          maxLife: 0.3,
        ),
      );
    }
  }

  int _segmentAt(double ringAngle, double pointAngle) {
    final rel = ((pointAngle - ringAngle) % (math.pi * 2) + math.pi * 2) %
        (math.pi * 2);
    return (rel ~/ (math.pi / 2)) % 4;
  }

  void _updateBot(double dt) {
    _botCooldown -= dt;
    if (!flightStarted) {
      hop();
      _botCooldown = 0.25;
      return;
    }

    // Find next ring above or enclosing orb
    _ColorRingObstacle? target;
    for (final ring in rings) {
      if (ring.worldY + ring.radius >= orbY - orbRadius) {
        target = ring;
        break;
      }
    }
    if (target == null) return;

    // Determine bottom & top intersection worldYs
    final bottomEdgeY = target.worldY - target.radius;
    final topEdgeY = target.worldY + target.radius;

    // Check which segment is currently facing bottom (-pi/2 in worldY-down, i.e. +pi/2 in screen Y)
    // In screen coordinates, ring bottom is at angle +pi/2, ring top is at angle -pi/2.
    final approachingBottom = orbY < bottomEdgeY;
    final insideRing = orbY >= bottomEdgeY - 0.04 && orbY < topEdgeY;

    bool arcMatches(double screenAngle, double lookaheadSec) {
      final futureRingAngle = target!.angle + target.angularSpeed * lookaheadSec;
      final seg = _segmentAt(futureRingAngle, screenAngle);
      return seg == orbColor;
    }

    final lookahead = difficulty == BotDifficulty.superHard
        ? 0.08
        : (difficulty == BotDifficulty.hard ? 0.11 : 0.18);

    // Keep hovering safely below ring bottom until matching color aligns
    if (approachingBottom) {
      final dist = bottomEdgeY - orbY;
      if (dist > 0.11 && orbVy < 0.05 && _botCooldown <= 0) {
        hop();
        _botCooldown = 0.22;
      } else if (dist <= 0.11 &&
          arcMatches(math.pi / 2, lookahead) &&
          _botCooldown <= 0) {
        hop();
        _botCooldown = 0.18;
      }
    } else if (insideRing) {
      final distTop = topEdgeY - orbY;
      if (distTop > 0.10 && orbVy < 0.05 && _botCooldown <= 0) {
        hop();
        _botCooldown = 0.2;
      } else if (distTop <= 0.10 &&
          arcMatches(-math.pi / 2, lookahead) &&
          _botCooldown <= 0) {
        hop();
        _botCooldown = 0.18;
      } else if (orbY < target.worldY - target.radius * 0.45 &&
          orbVy < -0.15 &&
          _botCooldown <= 0) {
        // Stay inside safe center if waiting for top arc
        hop();
        _botCooldown = 0.22;
      }
    } else if (orbVy < -0.1 && _botCooldown <= 0) {
      hop();
      _botCooldown = 0.24;
    }
  }

  /// Returns 'star', 'switch', 'crash', or null.
  String? step(double dt) {
    _updateSparks(sparks, dt);
    if (isFinished) return null;

    if (vsBot && activePlayer == 1) {
      _updateBot(dt);
    }

    for (final r in rings) {
      r.angle += r.angularSpeed * dt;
    }

    if (!flightStarted) return null;

    orbVy += gravity * dt;
    orbY += orbVy * dt;

    if (orbY - cameraY > 0.48) {
      cameraY = orbY - 0.48;
    }

    String? event;

    for (final ring in rings) {
      // Star pickup
      if (!ring.starCollected && (orbY - ring.worldY).abs() < 0.055) {
        ring.starCollected = true;
        scores[activePlayer]++;
        event = 'star';
      }

      // Color switcher pickup above ring
      final swY = ring.worldY + ring.radius + 0.11;
      if (!ring.switcherCollected && (orbY - swY).abs() < 0.045) {
        ring.switcherCollected = true;
        orbColor = ring.switcherColor;
        event ??= 'switch';
      }

      // Ring arc collision check at top & bottom crossing
      final dy = orbY - ring.worldY;
      final absDy = dy.abs();
      final innerR = ring.radius - ringThickness / 2 - orbRadius * 0.72;
      final outerR = ring.radius + ringThickness / 2 + orbRadius * 0.72;
      if (absDy >= innerR && absDy <= outerR) {
        // Screen Y increases downward, so worldY > ring.worldY is TOP (-pi/2)
        final screenAngle = dy > 0 ? -math.pi / 2 : math.pi / 2;
        final seg = _segmentAt(ring.angle, screenAngle);
        if (seg != orbColor) {
          return _handleCrash();
        }
      }
    }

    // Recycle passed rings below camera
    if (rings.isNotEmpty && rings.first.worldY < cameraY - 0.35) {
      rings.removeAt(0);
      _spawnRing(rings.last.worldY + 0.58, scores[activePlayer] + rings.length);
    }

    // Fell below screen
    if (orbY < cameraY - 0.04) {
      return _handleCrash();
    }

    return event;
  }

  String _handleCrash() {
    final c = palette[orbColor];
    for (int i = 0; i < 16; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      sparks.add(
        _ArcadeSpark(
          x: 0.5,
          y: (1.0 - (orbY - cameraY)).clamp(0.05, 0.95),
          vx: math.cos(a) * 0.3,
          vy: math.sin(a) * 0.3,
          color: c,
          life: 0.45,
          maxLife: 0.45,
        ),
      );
    }
    final total = vsBot ? 2 : playerCount;
    if (activePlayer + 1 < total) {
      activePlayer++;
      _resetTurn();
    } else {
      isFinished = true;
      winnerIndex = _highestUniqueWinner(scores);
    }
    return 'crash';
  }
}

class _ColorSwitchPainter extends CustomPainter {
  _ColorSwitchPainter({
    required this.engine,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _ColorSwitchEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    double toScreenY(double worldY) => h - (worldY - engine.cameraY) * h;

    // Rings, stars, and color switchers
    for (final ring in engine.rings) {
      final sy = toScreenY(ring.worldY);
      if (sy < -w * 0.4 || sy > h + w * 0.4) continue;
      final r = ring.radius * w;
      final strokeW = _ColorSwitchEngine.ringThickness * w;

      for (int seg = 0; seg < 4; seg++) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(cx, sy), radius: r),
          ring.angle + seg * (math.pi / 2),
          math.pi / 2,
          false,
          Paint()
            ..color = _ColorSwitchEngine.palette[seg]
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.butt,
        );
      }

      if (!ring.starCollected) {
        final starR = w * 0.036;
        canvas.drawCircle(
          Offset(cx, sy),
          starR * 1.4,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
        canvas.drawCircle(
          Offset(cx, sy),
          starR,
          Paint()..color = ArcadeColors.textPrimary,
        );
      }

      if (!ring.switcherCollected) {
        final swY = toScreenY(ring.worldY + ring.radius + 0.11);
        final swR = w * 0.03;
        for (int seg = 0; seg < 4; seg++) {
          canvas.drawArc(
            Rect.fromCircle(center: Offset(cx, swY), radius: swR),
            seg * math.pi / 2,
            math.pi / 2,
            true,
            Paint()..color = _ColorSwitchEngine.palette[seg],
          );
        }
      }
    }

    // Player orb
    final orbScreenY = toScreenY(engine.orbY);
    final orbR = _ColorSwitchEngine.orbRadius * w;
    final orbC = _ColorSwitchEngine.palette[engine.orbColor];
    canvas.drawCircle(
      Offset(cx, orbScreenY),
      orbR * 1.8,
      Paint()
        ..color = orbC.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
    canvas.drawCircle(Offset(cx, orbScreenY), orbR, Paint()..color = orbC);
    canvas.drawCircle(
      Offset(cx - orbR * 0.25, orbScreenY - orbR * 0.25),
      orbR * 0.32,
      Paint()..color = Colors.white.withValues(alpha: 0.65),
    );

    _paintSparks(canvas, size, engine.sparks);
  }

  @override
  bool shouldRepaint(covariant _ColorSwitchPainter oldDelegate) => false;
}

class ColorSwitchScreen extends StatefulWidget {
  const ColorSwitchScreen({
    super.key,
    required this.cache,
    this.initialSnapshot,
    this.launchConfig,
    this.onChangeMode,
  });

  final AppCacheController cache;
  final CachedGameState? initialSnapshot;
  final GameLaunchConfig? launchConfig;
  final VoidCallback? onChangeMode;

  @override
  State<ColorSwitchScreen> createState() => _ColorSwitchScreenState();
}

class _ColorSwitchScreenState extends State<ColorSwitchScreen>
    with SingleTickerProviderStateMixin {
  late final _ColorSwitchEngine _engine;
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration _lastTick = Duration.zero;
  Timer? _clockTimer;
  int _elapsedSeconds = 0;
  int _moveCount = 0;
  late String _sessionId;
  bool _showTurnCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _resultRecorded = false;

  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  @override
  void initState() {
    super.initState();
    final meta = GameCatalog.byId(GameId.colorSwitch);
    final cfg = _resolveConfig(
      meta: meta,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _difficulty = cfg.difficulty;
    _nextDifficulty = cfg.difficulty;
    _playerNames = cfg.playerNames;
    _engine = _ColorSwitchEngine(
      vsBot: cfg.vsBot,
      playerCount: cfg.playerCount,
      difficulty: cfg.difficulty,
    );
    _engine.reset();
    _sessionId = 'colorsw_${DateTime.now().millisecondsSinceEpoch}';
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _showTurnCurtain || _engine.isFinished) return;
      if (_engine.flightStarted) _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.colorSwitch);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    if (_showTurnCurtain) return;
    final event = _engine.step(dt);
    _repaint.value++;

    if (event == 'star') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {});
    } else if (event == 'switch') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    } else if (event == 'crash') {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      if (_engine.isFinished) {
        _finishMatch();
      } else {
        setState(() {
          if (!(_engine.vsBot && _engine.activePlayer == 1)) {
            _showTurnCurtain = true;
          }
        });
      }
    }
  }

  Future<void> _finishMatch() async {
    if (_resultRecorded) return;
    _resultRecorded = true;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    setState(() => _showVictoryOverlay = true);
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.colorSwitch,
      sessionId: _sessionId,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isHigh);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextVsBot: nextVsBot,
        nextPlayerCount: nextPlayerCount,
        nextDifficulty: _difficulty,
      );
      _elapsedSeconds = 0;
      _moveCount = 0;
      _sessionId = 'colorsw_${DateTime.now().millisecondsSinceEpoch}';
      _showTurnCurtain = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _resultRecorded = false;
      _repaint.value++;
    });
  }

  String _nameOf(int i) {
    if (_engine.vsBot && i == 1) return 'Bot (${_difficulty.label})';
    if (_playerNames.length > i && _playerNames[i].isNotEmpty) {
      return _playerNames[i];
    }
    return 'Player ${i + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.colorSwitch);
    final activeColor = ArcadeColors.playerColor(_engine.activePlayer);
    final winner = _engine.winnerIndex;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.activePlayer,
      playerCount: _engine.vsBot ? 2 : _engine.playerCount,
      scores: _engine.scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' stars',
      onChangePlayerCount: _engine.vsBot
          ? null
          : (c) => _restart(nextPlayerCount: c),
      statusBanner: _engine.isFinished
          ? null
          : _engine.vsBot && _engine.activePlayer == 1
              ? 'Bot (${_difficulty.label}) is hopping through rings...'
              : 'Tap to bounce · Pass only through the arc matching your orb!',
      isFinished: _engine.isFinished,
      winnerIndex: winner,
      victorySummary: winner == null
          ? 'Tied at ${_engine.scores[0]} stars!'
          : '${_nameOf(winner)} wins with ${_engine.scores[winner]} stars!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 0.72,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Container(
              decoration: _neonBoardDecoration(activeColor),
              clipBehavior: Clip.antiAlias,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  if (_showTurnCurtain || _engine.isFinished) return;
                  if (_engine.vsBot && _engine.activePlayer == 1) return;
                  _moveCount++;
                  _engine.hop();
                  ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _repaint.value++;
                  if (_engine.flightStarted) setState(() {});
                },
                child: CustomPaint(
                  painter: _ColorSwitchPainter(
                    engine: _engine,
                    repaint: _repaint,
                  ),
                ),
              ),
            ),
            if (!_engine.flightStarted && !_showTurnCurtain && !_engine.isFinished)
              IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _ColorSwitchEngine.palette[_engine.orbColor]
                            .withValues(alpha: 0.7),
                      ),
                    ),
                    child: const Text(
                      'TAP TO HOP',
                      style: TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ),
            if (_showTurnCurtain && !_engine.isFinished)
              Positioned.fill(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: PassDeviceCurtain(
                      playerName: _nameOf(_engine.activePlayer),
                      playerColor: activeColor,
                      prompt:
                          'Match your orb color to each rotating ring arc! Target: ${_engine.scores.reduce(math.max)} stars.',
                      buttonLabel: 'READY TO BOUNCE',
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onReveal: () {
                        ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
                        setState(() => _showTurnCurtain = false);
                      },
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
