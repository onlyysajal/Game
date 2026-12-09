import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

// ============================================================================
// SHARED ARCADE SUITE INFRASTRUCTURE
// ============================================================================

double hypot(num a, num b) => math.sqrt(a * a + b * b);

enum _TurnPhase { ready, playing, turnOver, finished }

class _NeonParticle {
  _NeonParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.color,
    required this.maxLife,
  }) : life = maxLife;

  double x;
  double y;
  double vx;
  double vy;
  double radius;
  Color color;
  double life;
  final double maxLife;

  void step(double dt, {double gravity = 0}) {
    vy += gravity * dt;
    x += vx * dt;
    y += vy * dt;
    life -= dt;
  }

  bool get alive => life > 0;
  double get alpha => (life / maxLife).clamp(0.0, 1.0);
}

class _FloatingPopup {
  _FloatingPopup({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.maxLife = 0.85,
  }) : life = maxLife;

  double x;
  double y;
  final String text;
  final Color color;
  double life;
  final double maxLife;

  void step(double dt) {
    y -= 34 * dt;
    life -= dt;
  }

  bool get alive => life > 0;
  double get alpha => (life / maxLife).clamp(0.0, 1.0);
}

double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

void _paintParticlesAndPopups(
  Canvas canvas,
  List<_NeonParticle> particles,
  List<_FloatingPopup> popups,
) {
  for (final p in particles) {
    final paint = Paint()..color = p.color.withValues(alpha: p.alpha * 0.9);
    canvas.drawCircle(Offset(p.x, p.y), p.radius * (0.4 + 0.6 * p.alpha), paint);
  }
  for (final pop in popups) {
    final tp = TextPainter(
      text: TextSpan(
        text: pop.text,
        style: TextStyle(
          color: pop.color.withValues(alpha: pop.alpha),
          fontSize: 12.5,
          fontWeight: FontWeight.w900,
          shadows: <Shadow>[
            Shadow(
              color: Colors.black.withValues(alpha: pop.alpha * 0.8),
              blurRadius: 6,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(pop.x - tp.width / 2, pop.y - tp.height / 2));
  }
}

/// Shared turn-based match tracker used across all 7 canvas arcade screens.
class _TurnMatchState {
  _TurnMatchState({
    required this.gameId,
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
    required this.playerNames,
  })  : nextDifficulty = difficulty,
        scores = List<int>.filled(playerCount, 0),
        sessionId =
            '${gameId.storageKey}_${DateTime.now().millisecondsSinceEpoch}';

  final GameId gameId;
  bool vsBot;
  int playerCount;
  BotDifficulty difficulty;
  BotDifficulty nextDifficulty;
  List<String> playerNames;
  List<int> scores;
  int activePlayer = 0;
  int moveCount = 0;
  int elapsedSeconds = 0;
  int lastTurnScore = 0;
  String lastTurnReason = '';
  _TurnPhase phase = _TurnPhase.ready;
  int? winnerIndex;
  bool isNewHighScore = false;
  bool showVictoryOverlay = false;
  String sessionId;

  bool get isBotTurn => vsBot && activePlayer == 1;
  bool get isFinished => phase == _TurnPhase.finished;

  String nameFor(int index) {
    if (vsBot && index == 1) return 'Bot · ${difficulty.label}';
    if (index >= 0 &&
        index < playerNames.length &&
        playerNames[index].trim().isNotEmpty) {
      return playerNames[index].trim();
    }
    return 'Player ${index + 1}';
  }

  void reset({bool? nextVsBot, int? nextPlayerCount}) {
    difficulty = nextDifficulty;
    if (nextVsBot != null) vsBot = nextVsBot;
    if (vsBot) {
      playerCount = 2;
    } else if (nextPlayerCount != null) {
      playerCount = nextPlayerCount;
    }
    scores = List<int>.filled(playerCount, 0);
    activePlayer = 0;
    moveCount = 0;
    elapsedSeconds = 0;
    lastTurnScore = 0;
    lastTurnReason = '';
    phase = _TurnPhase.ready;
    winnerIndex = null;
    isNewHighScore = false;
    showVictoryOverlay = false;
    sessionId = '${gameId.storageKey}_${DateTime.now().millisecondsSinceEpoch}';
  }

  void computeWinner() {
    int best = -1;
    int bestIdx = 0;
    int ties = 0;
    for (int i = 0; i < playerCount; i++) {
      if (scores[i] > best) {
        best = scores[i];
        bestIdx = i;
        ties = 1;
      } else if (scores[i] == best) {
        ties++;
      }
    }
    winnerIndex = ties > 1 ? null : bestIdx;
  }

  String buildSummary() {
    if (winnerIndex == null) {
      return 'Deadlock tie at ${scores[0]} pts!';
    }
    return '${nameFor(winnerIndex!)} dominated with ${scores[winnerIndex!]} pts!';
  }
}

/// Shared neon arcade canvas viewport with Ready, Turn-Over, and Bot overlays.
class _ArcadeCanvasViewport extends StatelessWidget {
  const _ArcadeCanvasViewport({
    required this.aspectRatio,
    required this.match,
    required this.accentColor,
    required this.painter,
    required this.readySubtitle,
    required this.actionLabel,
    required this.onStartTurn,
    this.onFastFinishBot,
    this.onTapDown,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.topBadges = const <Widget>[],
  });

  final double aspectRatio;
  final _TurnMatchState match;
  final Color accentColor;
  final CustomPainter painter;
  final String readySubtitle;
  final String actionLabel;
  final VoidCallback onStartTurn;
  final VoidCallback? onFastFinishBot;
  final void Function(Offset localPos, Size canvasSize)? onTapDown;
  final void Function(Offset localPos, Size canvasSize)? onPanStart;
  final void Function(Offset localPos, Size canvasSize)? onPanUpdate;
  final VoidCallback? onPanEnd;
  final List<Widget> topBadges;

  @override
  Widget build(BuildContext context) {
    final activeColor = ArcadeColors.playerColor(
        match.activePlayer % ArcadeColors.playerColors.length);

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Container(
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: activeColor.withValues(alpha: 0.45),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: activeColor.withValues(alpha: 0.16),
              blurRadius: 24,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20.5),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final canvasSize = constraints.biggest;
              final canInteract =
                  match.phase == _TurnPhase.playing && !match.isBotTurn;
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: canInteract && onTapDown != null
                        ? (d) => onTapDown!(d.localPosition, canvasSize)
                        : null,
                    onPanStart: canInteract && onPanStart != null
                        ? (d) => onPanStart!(d.localPosition, canvasSize)
                        : null,
                    onPanUpdate: canInteract && onPanUpdate != null
                        ? (d) => onPanUpdate!(d.localPosition, canvasSize)
                        : null,
                    onPanEnd: canInteract && onPanEnd != null
                        ? (_) => onPanEnd!()
                        : null,
                    child: CustomPaint(
                      painter: painter,
                      size: Size.infinite,
                    ),
                  ),
              if (topBadges.isNotEmpty)
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: IgnorePointer(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      children: topBadges,
                    ),
                  ),
                ),
              if (match.phase == _TurnPhase.playing &&
                  match.isBotTurn &&
                  onFastFinishBot != null)
                Positioned(
                  bottom: 10,
                  right: 12,
                  child: Material(
                    color: ArcadeColors.bgSurface.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: onFastFinishBot,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: match.difficulty.color.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.fast_forward_rounded,
                              size: 16,
                              color: match.difficulty.color,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'FAST-FINISH BOT',
                              style: TextStyle(
                                color: match.difficulty.color,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (match.phase == _TurnPhase.ready)
                _TurnPromptOverlay(
                  title: '${match.nameFor(match.activePlayer).toUpperCase()}\'S TURN',
                  subtitle: match.isBotTurn
                      ? 'Bot AI (${match.difficulty.label}) deploying...'
                      : readySubtitle,
                  buttonLabel: match.isBotTurn ? 'BOT STARTING...' : actionLabel,
                  accentColor: activeColor,
                  onAction: match.isBotTurn ? null : onStartTurn,
                ),
                  if (match.phase == _TurnPhase.turnOver)
                    _TurnPromptOverlay(
                      title: '${match.scores[match.activePlayer]} PTS',
                      subtitle: match.lastTurnReason,
                      buttonLabel: match.activePlayer + 1 < match.playerCount
                          ? 'NEXT: ${match.nameFor(match.activePlayer + 1).toUpperCase()}'
                          : 'VIEW RESULTS',
                      accentColor: activeColor,
                      onAction: onStartTurn,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CanvasHudPill extends StatelessWidget {
  const _CanvasHudPill({
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: ArcadeColors.bgDeep.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _TurnPromptOverlay extends StatelessWidget {
  const _TurnPromptOverlay({
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.accentColor,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final String buttonLabel;
  final Color accentColor;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onAction,
      child: Container(
        color: ArcadeColors.bgDeep.withValues(alpha: 0.74),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: BoxDecoration(
            color: ArcadeColors.bgSurface.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.6),
              width: 1.5,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: accentColor.withValues(alpha: 0.25),
                blurRadius: 24,
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 14),
                ArcadeButton(
                  label: buttonLabel,
                  color: accentColor,
                  compact: true,
                  onPressed: onAction,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 1. ENDLESS RUNNER (Cyber Dash — GameId.endlessRunner)
// ============================================================================

enum _RunnerObsKind { laser, doubleLaser, drone }

class _RunnerObstacle {
  _RunnerObstacle({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.kind,
    this.phase = 0,
  });

  double x;
  double y;
  double w;
  double h;
  final _RunnerObsKind kind;
  double phase;
}

class _RunnerShard {
  _RunnerShard({required this.x, required this.y});
  double x;
  double y;
  bool collected = false;
}

class _RunnerEngine {
  static const double worldW = 400;
  static const double worldH = 270;
  static const double groundY = 218;
  static const double runnerX = 76;
  static const double runnerW = 22;
  static const double runnerH = 30;
  static const double gravity = 1380;
  static const double jumpVel = -475;
  static const double doubleJumpVel = -415;

  final math.Random _rng = math.Random();
  double runnerY = groundY - runnerH;
  double runnerVy = 0;
  int jumpsLeft = 2;
  double speed = 210;
  double distance = 0;
  int bonusScore = 0;
  double spawnCooldown = 0.9;
  double runAnim = 0;
  double shakeTimer = 0;
  bool crashed = false;
  double turnElapsed = 0;

  final List<_RunnerObstacle> obstacles = <_RunnerObstacle>[];
  final List<_RunnerShard> shards = <_RunnerShard>[];
  final List<_NeonParticle> particles = <_NeonParticle>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  int get score => (distance / 11).floor() + bonusScore;

  void reset() {
    runnerY = groundY - runnerH;
    runnerVy = 0;
    jumpsLeft = 2;
    speed = 210;
    distance = 0;
    bonusScore = 0;
    spawnCooldown = 0.75;
    runAnim = 0;
    shakeTimer = 0;
    crashed = false;
    turnElapsed = 0;
    obstacles.clear();
    shards.clear();
    particles.clear();
    popups.clear();
  }

  bool jump() {
    if (crashed || jumpsLeft <= 0) return false;
    final isDouble = jumpsLeft == 1;
    runnerVy = isDouble ? doubleJumpVel : jumpVel;
    jumpsLeft--;
    final color = isDouble ? ArcadeColors.emerald : ArcadeColors.cyan;
    for (int i = 0; i < 10; i++) {
      final angle = math.pi * (0.2 + 0.6 * _rng.nextDouble());
      final spd = 40 + _rng.nextDouble() * 90;
      particles.add(
        _NeonParticle(
          x: runnerX + runnerW / 2,
          y: runnerY + runnerH,
          vx: math.cos(angle) * spd - 45,
          vy: math.sin(angle) * spd,
          radius: isDouble ? 3.4 : 2.6,
          color: color,
          maxLife: 0.32,
        ),
      );
    }
    return true;
  }

  /// Steps physics and returns events: (jumped, scoredShard, crashedNow).
  ({bool shard, bool crash}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool pickedShard = false;
    bool crashedNow = false;
    if (crashed) {
      _stepVisuals(dt);
      return (shard: false, crash: false);
    }

    turnElapsed += dt;
    runAnim += dt * (speed / 35);
    speed = (210 + turnElapsed * 9.2).clamp(210.0, 495.0);
    distance += speed * dt;

    if (isBot) {
      _runBot(difficulty);
    }

    runnerVy += gravity * dt;
    runnerY += runnerVy * dt;
    if (runnerY >= groundY - runnerH) {
      runnerY = groundY - runnerH;
      runnerVy = 0;
      jumpsLeft = 2;
    }

    spawnCooldown -= dt;
    if (spawnCooldown <= 0) {
      _spawnWave();
      final minGap = (0.58 - (speed - 210) / 1400).clamp(0.36, 0.58);
      spawnCooldown = minGap + _rng.nextDouble() * 0.45;
    }

    final rx1 = runnerX + 4;
    final ry1 = runnerY + 4;
    final rx2 = runnerX + runnerW - 4;
    final ry2 = runnerY + runnerH - 3;

    for (final obs in obstacles) {
      obs.x -= speed * dt;
      if (obs.kind == _RunnerObsKind.drone) {
        obs.phase += dt * 4.5;
      }
      final oy = obs.kind == _RunnerObsKind.drone
          ? obs.y + math.sin(obs.phase) * 5
          : obs.y;
      if (rx2 > obs.x + 2 &&
          rx1 < obs.x + obs.w - 2 &&
          ry2 > oy + 2 &&
          ry1 < oy + obs.h - 2) {
        crashed = true;
        crashedNow = true;
        shakeTimer = 0.35;
        for (int i = 0; i < 24; i++) {
          final a = _rng.nextDouble() * math.pi * 2;
          final s = 60 + _rng.nextDouble() * 190;
          particles.add(
            _NeonParticle(
              x: runnerX + runnerW / 2,
              y: runnerY + runnerH / 2,
              vx: math.cos(a) * s,
              vy: math.sin(a) * s - 40,
              radius: 3 + _rng.nextDouble() * 2.5,
              color: i.isEven ? ArcadeColors.coral : ArcadeColors.amber,
              maxLife: 0.55,
            ),
          );
        }
        break;
      }
    }
    obstacles.removeWhere((o) => o.x + o.w < -30);

    for (final s in shards) {
      s.x -= speed * dt;
      if (!s.collected &&
          (s.x - (runnerX + runnerW / 2)).abs() < 18 &&
          (s.y - (runnerY + runnerH / 2)).abs() < 20) {
        s.collected = true;
        bonusScore += 15;
        pickedShard = true;
        popups.add(
          _FloatingPopup(
            x: s.x,
            y: s.y - 8,
            text: '+15',
            color: ArcadeColors.emerald,
          ),
        );
      }
    }
    shards.removeWhere((s) => s.collected || s.x < -20);

    _stepVisuals(dt);
    return (shard: pickedShard, crash: crashedNow);
  }

  void _stepVisuals(double dt) {
    if (shakeTimer > 0) shakeTimer = math.max(0, shakeTimer - dt);
    for (final p in particles) {
      p.step(dt, gravity: 280);
    }
    particles.removeWhere((p) => !p.alive);
    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((pop) => !pop.alive);
  }

  void _spawnWave() {
    final roll = _rng.nextDouble();
    final spawnX = worldW + 25;
    if (roll < 0.45) {
      final h = 26 + _rng.nextDouble() * 22;
      obstacles.add(
        _RunnerObstacle(
          x: spawnX,
          y: groundY - h,
          w: 16,
          h: h,
          kind: _RunnerObsKind.laser,
        ),
      );
      if (_rng.nextDouble() < 0.6) {
        shards.add(_RunnerShard(x: spawnX + 8, y: groundY - h - 38));
      }
    } else if (roll < 0.75) {
      final h = 28 + _rng.nextDouble() * 14;
      obstacles.add(
        _RunnerObstacle(
          x: spawnX,
          y: groundY - h,
          w: 44,
          h: h,
          kind: _RunnerObsKind.doubleLaser,
        ),
      );
      shards.add(_RunnerShard(x: spawnX + 22, y: groundY - h - 46));
    } else {
      // High drone (run under) or low drone (jump over)
      final high = _rng.nextBool();
      final y = high ? groundY - 68.0 : groundY - 40.0;
      obstacles.add(
        _RunnerObstacle(
          x: spawnX,
          y: y,
          w: 28,
          h: 18,
          kind: _RunnerObsKind.drone,
          phase: _rng.nextDouble() * math.pi * 2,
        ),
      );
      if (high) {
        shards.add(_RunnerShard(x: spawnX + 14, y: groundY - 22));
      }
    }
  }

  void _runBot(BotDifficulty difficulty) {
    _RunnerObstacle? nextObs;
    double minDist = double.infinity;
    for (final o in obstacles) {
      final dist = o.x - (runnerX + runnerW);
      if (dist > -o.w * 0.5 && dist < minDist) {
        minDist = dist;
        nextObs = o;
      }
    }
    if (nextObs == null) return;

    final tti = minDist / speed;
    final onGround = runnerY >= groundY - runnerH - 1;

    // High drone can be run underneath safely
    if (nextObs.kind == _RunnerObsKind.drone && nextObs.y < groundY - 56) {
      return;
    }

    if (difficulty == BotDifficulty.easy) {
      if (onGround && minDist < 62 && _rng.nextDouble() > 0.14) {
        jump();
      } else if (!onGround &&
          jumpsLeft == 1 &&
          runnerVy > 20 &&
          minDist < 38 &&
          nextObs.h > 35 &&
          _rng.nextDouble() > 0.45) {
        jump();
      }
    } else if (difficulty == BotDifficulty.hard) {
      if (onGround && tti < 0.30 && minDist > -5) {
        jump();
      } else if (!onGround &&
          jumpsLeft == 1 &&
          runnerVy > 0 &&
          minDist > -8 &&
          minDist < 42 &&
          runnerY + runnerH > nextObs.y - 4) {
        jump();
      }
    } else {
      // SuperHard: predictive jump timing + shard intercept, slight human-like limit at max speed
      if (onGround && tti <= 0.33 && minDist > -4) {
        jump();
      } else if (!onGround &&
          jumpsLeft == 1 &&
          runnerVy > -40 &&
          minDist > -10 &&
          minDist < 54 &&
          runnerY + runnerH > nextObs.y - 6) {
        jump();
      } else if (onGround && tti > 0.7) {
        for (final s in shards) {
          final sd = s.x - (runnerX + runnerW);
          if (!s.collected && sd > 15 && sd < 75 && s.y < groundY - 45) {
            jump();
            break;
          }
        }
      }
    }
  }
}

class _RunnerPainter extends CustomPainter {
  _RunnerPainter({
    required this.engine,
    required this.playerColor,
  });

  final _RunnerEngine engine;
  final Color playerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / _RunnerEngine.worldW;
    final sy = size.height / _RunnerEngine.worldH;
    canvas.save();
    canvas.scale(sx, sy);

    if (engine.shakeTimer > 0) {
      final mag = (engine.shakeTimer / 0.35) * 4.5;
      canvas.translate(
        math.sin(engine.turnElapsed * 70) * mag,
        math.cos(engine.turnElapsed * 55) * mag,
      );
    }

    // Parallax neon skyline grid
    final gridPaint = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    final offset = (engine.distance * 0.35) % 40;
    for (double x = -offset; x <= _RunnerEngine.worldW; x += 40) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, _RunnerEngine.groundY),
        gridPaint,
      );
    }
    for (double y = 38; y < _RunnerEngine.groundY; y += 36) {
      canvas.drawLine(Offset(0, y), Offset(_RunnerEngine.worldW, y), gridPaint);
    }

    // Neon floor
    final floorRect = Rect.fromLTWH(
      0,
      _RunnerEngine.groundY,
      _RunnerEngine.worldW,
      _RunnerEngine.worldH - _RunnerEngine.groundY,
    );
    canvas.drawRect(
      floorRect,
      Paint()..color = ArcadeColors.bgElevated.withValues(alpha: 0.85),
    );
    canvas.drawLine(
      const Offset(0, _RunnerEngine.groundY),
      const Offset(_RunnerEngine.worldW, _RunnerEngine.groundY),
      Paint()
        ..color = playerColor
        ..strokeWidth = 2.4,
    );

    // Data shards
    for (final s in engine.shards) {
      if (s.collected) continue;
      final path = Path()
        ..moveTo(s.x, s.y - 8)
        ..lineTo(s.x + 7, s.y)
        ..lineTo(s.x, s.y + 8)
        ..lineTo(s.x - 7, s.y)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = ArcadeColors.emerald.withValues(alpha: 0.28),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = ArcadeColors.emerald
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }

    // Obstacles
    for (final o in engine.obstacles) {
      if (o.kind == _RunnerObsKind.drone) {
        final oy = o.y + math.sin(o.phase) * 5;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(o.x, oy, o.w, o.h),
          const Radius.circular(6),
        );
        canvas.drawRRect(
          rect,
          Paint()..color = ArcadeColors.violet.withValues(alpha: 0.35),
        );
        canvas.drawRRect(
          rect,
          Paint()
            ..color = ArcadeColors.coral
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        canvas.drawCircle(
          Offset(o.x + 8, oy + o.h / 2),
          3.5,
          Paint()..color = ArcadeColors.amber,
        );
      } else {
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(o.x, o.y, o.w, o.h),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          rect,
          Paint()..color = ArcadeColors.coral.withValues(alpha: 0.28),
        );
        canvas.drawRRect(
          rect,
          Paint()
            ..color = ArcadeColors.coral
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        // Inner core beam
        canvas.drawLine(
          Offset(o.x + o.w / 2, o.y + 3),
          Offset(o.x + o.w / 2, o.y + o.h - 2),
          Paint()
            ..color = ArcadeColors.amber.withValues(alpha: 0.85)
            ..strokeWidth = 2.5,
        );
      }
    }

    // Cyber runner character
    if (!engine.crashed) {
      final rx = _RunnerEngine.runnerX;
      final ry = engine.runnerY;
      final rw = _RunnerEngine.runnerW;
      final rh = _RunnerEngine.runnerH;

      // Trailing neon scarf
      final scarfY = ry + 10 + math.sin(engine.runAnim * 2) * 3;
      canvas.drawLine(
        Offset(rx + 2, ry + 10),
        Offset(rx - 14, scarfY),
        Paint()
          ..color = playerColor.withValues(alpha: 0.65)
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round,
      );

      final body = RRect.fromRectAndRadius(
        Rect.fromLTWH(rx, ry, rw, rh - 6),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        body,
        Paint()..color = playerColor.withValues(alpha: 0.28),
      );
      canvas.drawRRect(
        body,
        Paint()
          ..color = playerColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      // Visor
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rx + 10, ry + 5, 10, 5),
          const Radius.circular(2),
        ),
        Paint()..color = ArcadeColors.textPrimary,
      );
      // Animated legs
      final stride = engine.jumpsLeft < 2 ? 4.0 : math.sin(engine.runAnim * 2.2) * 6;
      final legPaint = Paint()
        ..color = playerColor
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(rx + 7, ry + rh - 6),
        Offset(rx + 7 + stride, ry + rh),
        legPaint,
      );
      canvas.drawLine(
        Offset(rx + 15, ry + rh - 6),
        Offset(rx + 15 - stride, ry + rh),
        legPaint,
      );
    }

    _paintParticlesAndPopups(canvas, engine.particles, engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RunnerPainter oldDelegate) => true;
}

class EndlessRunnerScreen extends StatefulWidget {
  const EndlessRunnerScreen({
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
  State<EndlessRunnerScreen> createState() => _EndlessRunnerScreenState();
}

class _EndlessRunnerScreenState extends State<EndlessRunnerScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _RunnerEngine _engine = _RunnerEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.endlessRunner);
    _match = _TurnMatchState(
      gameId: GameId.endlessRunner,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount:
          (cfg?.vsBot ?? false) ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.endlessRunner);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;

    if (_match.phase != _TurnPhase.playing) return;
    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (res.shard) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    }
    if (res.crash) {
      _finishCurrentTurn();
    } else {
      setState(() {});
    }
  }

  void _startTurnOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startTurnOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4200 && !_engine.crashed; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishCurrentTurn();
  }

  void _finishCurrentTurn() {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    final score = _engine.score;
    _match.scores[_match.activePlayer] = score;
    _match.moveCount++;
    _match.lastTurnScore = score;
    _match.lastTurnReason =
        '${_match.nameFor(_match.activePlayer)} crashed at ${(_engine.speed).round()} px/s!';

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.endlessRunner,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() {
      _match.reset(nextVsBot: nextVsBot, nextPlayerCount: nextPlayerCount);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.endlessRunner);
    final activeColor = ArcadeColors.playerColor(
        _match.activePlayer % ArcadeColors.playerColors.length);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: _match.playerCount,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) running cyber track...'
              : 'Tap to jump · Tap mid-air for double jump',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      onChangePlayerCount: (c) => _restart(nextPlayerCount: c),
      board: _ArcadeCanvasViewport(
        aspectRatio: _RunnerEngine.worldW / _RunnerEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter: _RunnerPainter(engine: _engine, playerColor: activeColor),
        readySubtitle:
            'Tap to leap laser barriers & tap again mid-air to double-jump!',
        actionLabel: 'START RUN',
        onStartTurn: _startTurnOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onTapDown: (_, __) {
          if (_engine.jump()) {
            ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
          }
        },
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'SCORE ${_engine.score}',
            color: activeColor,
            icon: Icons.bolt_rounded,
          ),
          _CanvasHudPill(
            label: '${_engine.speed.round()} PX/S',
            color: ArcadeColors.amber,
            icon: Icons.speed_rounded,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. AVOID OBSTACLES (Meteor Dodge — GameId.avoidObstacles)
// ============================================================================

class _Meteor {
  _Meteor({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.rotSpeed,
    required this.color,
    required this.seed,
  });

  double x;
  double y;
  double vx;
  double vy;
  double radius;
  double rot = 0;
  double rotSpeed;
  Color color;
  int seed;
}

class _DodgePickup {
  _DodgePickup({
    required this.x,
    required this.y,
    required this.vy,
    required this.isShield,
  });

  double x;
  double y;
  double vy;
  final bool isShield;
  bool collected = false;
}

class _MeteorDodgeEngine {
  static const double worldW = 340;
  static const double worldH = 400;
  static const double shipY = 348;
  static const double shipRadius = 14;

  final math.Random _rng = math.Random();
  double shipX = worldW / 2;
  double prevShipX = worldW / 2;
  double targetShipX = worldW / 2;
  bool hasShield = false;
  double invulnTimer = 0;
  double spawnTimer = 0.45;
  double pickupTimer = 2.8;
  double turnElapsed = 0;
  int bonusPoints = 0;
  bool crashed = false;

  final List<_Meteor> meteors = <_Meteor>[];
  final List<_DodgePickup> pickups = <_DodgePickup>[];
  final List<_NeonParticle> particles = <_NeonParticle>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];
  final List<Offset> stars = List<Offset>.generate(
    36,
    (i) => Offset(((i * 97) % 340).toDouble(), ((i * 53) % 400).toDouble()),
  );

  int get score => (turnElapsed * 12).floor() + bonusPoints;

  void reset() {
    shipX = worldW / 2;
    prevShipX = shipX;
    targetShipX = shipX;
    hasShield = false;
    invulnTimer = 0;
    spawnTimer = 0.4;
    pickupTimer = 2.6;
    turnElapsed = 0;
    bonusPoints = 0;
    crashed = false;
    meteors.clear();
    pickups.clear();
    particles.clear();
    popups.clear();
  }

  void setTargetX(double x) {
    targetShipX = x.clamp(24.0, worldW - 24.0);
  }

  ({bool shield, bool hitShield, bool crash}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool gotShield = false;
    bool hitShield = false;
    bool crashedNow = false;

    for (int i = 0; i < stars.length; i++) {
      final speed = 30.0 + (i % 3) * 28;
      var ny = stars[i].dy + speed * dt;
      if (ny > worldH) ny -= worldH;
      stars[i] = Offset(stars[i].dx, ny);
    }

    if (crashed) {
      _stepEffects(dt);
      return (shield: false, hitShield: false, crash: false);
    }

    turnElapsed += dt;
    if (invulnTimer > 0) invulnTimer = math.max(0, invulnTimer - dt);

    prevShipX = shipX;
    if (isBot) {
      _runBot(dt, difficulty);
    } else {
      final diff = targetShipX - shipX;
      shipX += diff * (dt * 18).clamp(0.0, 1.0);
    }

    spawnTimer -= dt;
    if (spawnTimer <= 0) {
      _spawnMeteor();
      final rate = (0.42 - turnElapsed * 0.0085).clamp(0.15, 0.42);
      spawnTimer = rate + _rng.nextDouble() * 0.14;
    }

    pickupTimer -= dt;
    if (pickupTimer <= 0) {
      pickups.add(
        _DodgePickup(
          x: 30 + _rng.nextDouble() * (worldW - 60),
          y: -18,
          vy: 120 + _rng.nextDouble() * 45,
          isShield: _rng.nextDouble() < 0.72,
        ),
      );
      pickupTimer = 3.2 + _rng.nextDouble() * 2.2;
    }

    for (final p in pickups) {
      p.y += p.vy * dt;
      if (!p.collected &&
          hypot(p.x - shipX, p.y - shipY) < shipRadius + 13) {
        p.collected = true;
        gotShield = true;
        if (p.isShield) {
          hasShield = true;
          bonusPoints += 25;
          popups.add(
            _FloatingPopup(
              x: shipX,
              y: shipY - 22,
              text: 'SHIELD +25',
              color: ArcadeColors.cyan,
            ),
          );
        } else {
          bonusPoints += 40;
          popups.add(
            _FloatingPopup(
              x: shipX,
              y: shipY - 22,
              text: 'STAR +40',
              color: ArcadeColors.amber,
            ),
          );
        }
      }
    }
    pickups.removeWhere((p) => p.collected || p.y > worldH + 25);

    for (final m in meteors) {
      m.x += m.vx * dt;
      m.y += m.vy * dt;
      m.rot += m.rotSpeed * dt;

      if (invulnTimer <= 0 &&
          hypot(m.x - shipX, m.y - shipY) < shipRadius + m.radius - 3) {
        if (hasShield) {
          hasShield = false;
          invulnTimer = 0.85;
          hitShield = true;
          m.y = worldH + 100;
          for (int i = 0; i < 16; i++) {
            final a = (i / 16) * math.pi * 2;
            particles.add(
              _NeonParticle(
                x: shipX,
                y: shipY,
                vx: math.cos(a) * 140,
                vy: math.sin(a) * 140,
                radius: 3,
                color: ArcadeColors.cyan,
                maxLife: 0.4,
              ),
            );
          }
          popups.add(
            _FloatingPopup(
              x: shipX,
              y: shipY - 20,
              text: 'SHIELD SAVED!',
              color: ArcadeColors.cyan,
            ),
          );
        } else {
          crashed = true;
          crashedNow = true;
          for (int i = 0; i < 24; i++) {
            final a = _rng.nextDouble() * math.pi * 2;
            final s = 50 + _rng.nextDouble() * 190;
            particles.add(
              _NeonParticle(
                x: shipX,
                y: shipY,
                vx: math.cos(a) * s,
                vy: math.sin(a) * s,
                radius: 3.5,
                color: i.isEven ? ArcadeColors.coral : ArcadeColors.amber,
                maxLife: 0.55,
              ),
            );
          }
          break;
        }
      }
    }
    meteors.removeWhere((m) => m.y > worldH + 40);
    _stepEffects(dt);

    return (shield: gotShield, hitShield: hitShield, crash: crashedNow);
  }

  void _stepEffects(double dt) {
    for (final p in particles) {
      p.step(dt);
    }
    particles.removeWhere((p) => !p.alive);
    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((p) => !p.alive);
  }

  void _spawnMeteor() {
    final radius = 12 + _rng.nextDouble() * 14;
    final x = 22 + _rng.nextDouble() * (worldW - 44);
    final vy = 155 + turnElapsed * 4.2 + _rng.nextDouble() * 85;
    final vx = (_rng.nextDouble() - 0.5) * 65;
    meteors.add(
      _Meteor(
        x: x,
        y: -radius - 8,
        vx: vx,
        vy: vy,
        radius: radius,
        rotSpeed: (_rng.nextDouble() - 0.5) * 4.5,
        color: _rng.nextDouble() < 0.7 ? ArcadeColors.coral : ArcadeColors.amber,
        seed: _rng.nextInt(100),
      ),
    );
  }

  void _runBot(double dt, BotDifficulty difficulty) {
    final maxSpeed = difficulty == BotDifficulty.easy
        ? 165.0
        : difficulty == BotDifficulty.hard
            ? 285.0
            : 430.0;
    final horizon = difficulty == BotDifficulty.easy
        ? 0.35
        : difficulty == BotDifficulty.hard
            ? 0.65
            : 0.95;

    double bestX = shipX;
    double bestScore = -1e9;

    for (double cx = 26; cx <= worldW - 26; cx += 14) {
      double safety = 999.0;
      for (final m in meteors) {
        if (m.y > shipY + 18) continue;
        final tMax = difficulty == BotDifficulty.easy ? 0.25 : horizon;
        final steps = difficulty == BotDifficulty.superHard ? 4 : 2;
        for (int s = 1; s <= steps; s++) {
          final t = tMax * (s / steps);
          final px = m.x + m.vx * t;
          final py = m.y + m.vy * t;
          final d = hypot(px - cx, py - shipY) - (m.radius + shipRadius);
          if (d < safety) safety = d;
        }
      }
      double scoreVal = safety.clamp(-100.0, 85.0) * 2.2;
      // Bias toward center slightly
      scoreVal -= (cx - worldW / 2).abs() * 0.06;
      // Avoid sharp unnecessary jitter
      scoreVal -= (cx - shipX).abs() * 0.04;

      if (difficulty != BotDifficulty.easy) {
        for (final p in pickups) {
          final d = hypot(p.x - cx, p.y - shipY);
          if (p.y < shipY && d < 180) {
            scoreVal += (180 - d) *
                (difficulty == BotDifficulty.superHard ? 0.55 : 0.28);
          }
        }
      }

      if (scoreVal > bestScore) {
        bestScore = scoreVal;
        bestX = cx;
      }
    }

    final delta = bestX - shipX;
    final stepMove = delta.clamp(-maxSpeed * dt, maxSpeed * dt);
    shipX = (shipX + stepMove).clamp(24.0, worldW - 24.0);
  }
}

class _MeteorDodgePainter extends CustomPainter {
  _MeteorDodgePainter({
    required this.engine,
    required this.playerColor,
  });

  final _MeteorDodgeEngine engine;
  final Color playerColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / _MeteorDodgeEngine.worldW,
      size.height / _MeteorDodgeEngine.worldH,
    );

    // Starfield
    for (int i = 0; i < engine.stars.length; i++) {
      final s = engine.stars[i];
      canvas.drawCircle(
        s,
        i % 3 == 0 ? 1.5 : 0.9,
        Paint()..color = Colors.white.withValues(alpha: 0.25 + (i % 3) * 0.15),
      );
    }

    // Pickups
    for (final p in engine.pickups) {
      final color = p.isShield ? ArcadeColors.cyan : ArcadeColors.amber;
      canvas.drawCircle(
        Offset(p.x, p.y),
        13,
        Paint()..color = color.withValues(alpha: 0.2),
      );
      canvas.drawCircle(
        Offset(p.x, p.y),
        9,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      canvas.drawCircle(
        Offset(p.x, p.y),
        4,
        Paint()..color = color,
      );
    }

    // Meteors
    for (final m in engine.meteors) {
      final path = Path();
      const verts = 7;
      for (int i = 0; i < verts; i++) {
        final a = m.rot + (i / verts) * math.pi * 2;
        final wobble = 0.78 + ((m.seed + i * 3) % 5) * 0.08;
        final pt = Offset(
          m.x + math.cos(a) * m.radius * wobble,
          m.y + math.sin(a) * m.radius * wobble,
        );
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = m.color.withValues(alpha: 0.28),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = m.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // Player Spacecraft
    if (!engine.crashed) {
      final blinkOff =
          engine.invulnTimer > 0 && ((engine.invulnTimer * 16).floor().isEven);
      if (!blinkOff) {
        final sx = engine.shipX;
        const sy = _MeteorDodgeEngine.shipY;
        final tilt = ((engine.shipX - engine.prevShipX) * 0.05).clamp(-0.35, 0.35);

        canvas.save();
        canvas.translate(sx, sy);
        canvas.rotate(tilt);

        // Thruster flame
        canvas.drawPath(
          Path()
            ..moveTo(-5, 11)
            ..lineTo(0, 22 + math.sin(engine.turnElapsed * 35) * 4)
            ..lineTo(5, 11)
            ..close(),
          Paint()..color = ArcadeColors.amber.withValues(alpha: 0.85),
        );

        final shipPath = Path()
          ..moveTo(0, -16)
          ..lineTo(14, 12)
          ..lineTo(0, 7)
          ..lineTo(-14, 12)
          ..close();
        canvas.drawPath(
          shipPath,
          Paint()..color = playerColor.withValues(alpha: 0.28),
        );
        canvas.drawPath(
          shipPath,
          Paint()
            ..color = playerColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        canvas.restore();

        if (engine.hasShield) {
          canvas.drawCircle(
            Offset(sx, sy),
            21,
            Paint()
              ..color = ArcadeColors.cyan.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }
      }
    }

    _paintParticlesAndPopups(canvas, engine.particles, engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MeteorDodgePainter oldDelegate) => true;
}

class AvoidObstaclesScreen extends StatefulWidget {
  const AvoidObstaclesScreen({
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
  State<AvoidObstaclesScreen> createState() => _AvoidObstaclesScreenState();
}

class _AvoidObstaclesScreenState extends State<AvoidObstaclesScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _MeteorDodgeEngine _engine = _MeteorDodgeEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.avoidObstacles);
    _match = _TurnMatchState(
      gameId: GameId.avoidObstacles,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount:
          (cfg?.vsBot ?? false) ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.avoidObstacles);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (res.shield) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else if (res.hitShield) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    }
    if (res.crash) {
      _finishTurn();
    } else {
      setState(() {});
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4200 && !_engine.crashed; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    final score = _engine.score;
    _match.scores[_match.activePlayer] = score;
    _match.moveCount++;
    _match.lastTurnScore = score;
    _match.lastTurnReason =
        'Survived ${_engine.turnElapsed.toStringAsFixed(1)}s in the meteor belt!';

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.avoidObstacles,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() {
      _match.reset(nextVsBot: nextVsBot, nextPlayerCount: nextPlayerCount);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.avoidObstacles);
    final activeColor = ArcadeColors.playerColor(
        _match.activePlayer % ArcadeColors.playerColors.length);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: _match.playerCount,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) weaving through meteors...'
              : 'Drag horizontally to dodge meteors & collect shields',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      onChangePlayerCount: (c) => _restart(nextPlayerCount: c),
      board: _ArcadeCanvasViewport(
        aspectRatio: _MeteorDodgeEngine.worldW / _MeteorDodgeEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter:
            _MeteorDodgePainter(engine: _engine, playerColor: activeColor),
        readySubtitle:
            'Drag left & right to dodge meteors. Cyan orbs grant a protective shield!',
        actionLabel: 'LAUNCH CRAFT',
        onStartTurn: _startOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onTapDown: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _MeteorDodgeEngine.worldW),
        onPanStart: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _MeteorDodgeEngine.worldW),
        onPanUpdate: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _MeteorDodgeEngine.worldW),
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'SCORE ${_engine.score}',
            color: activeColor,
            icon: Icons.bolt_rounded,
          ),
          _CanvasHudPill(
            label: _engine.hasShield ? 'SHIELD ON' : 'NO SHIELD',
            color:
                _engine.hasShield ? ArcadeColors.cyan : ArcadeColors.textMuted,
            icon: Icons.shield_rounded,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. SPACE INVADERS (Galactic Wave — GameId.spaceInvaders)
// ============================================================================

class _AlienUnit {
  _AlienUnit({
    required this.row,
    required this.col,
    required this.x,
    required this.y,
    required this.points,
    required this.color,
  });

  final int row;
  final int col;
  double x;
  double y;
  final int points;
  final Color color;
  bool alive = true;
}

class _BunkerBlock {
  _BunkerBlock({required this.x, required this.y, required this.w, required this.h});
  final double x;
  final double y;
  final double w;
  final double h;
  int hp = 2;
}

class _LaserBolt {
  _LaserBolt({required this.x, required this.y, required this.vy, required this.fromPlayer});
  double x;
  double y;
  double vy;
  final bool fromPlayer;
  bool active = true;
}

class _InvadersEngine {
  static const double worldW = 340;
  static const double worldH = 400;
  static const double fighterY = 358;

  final math.Random _rng = math.Random();
  double fighterX = worldW / 2;
  double targetFighterX = worldW / 2;
  int lives = 3;
  int wave = 1;
  int score = 0;
  double invulnTimer = 0;
  double fireTimer = 0;
  double enemyFireTimer = 0.85;
  double alienDir = 1;
  double animClock = 0;
  bool turnEnded = false;
  String endReason = '';

  final List<_AlienUnit> aliens = <_AlienUnit>[];
  final List<_BunkerBlock> bunkers = <_BunkerBlock>[];
  final List<_LaserBolt> bolts = <_LaserBolt>[];
  final List<_NeonParticle> particles = <_NeonParticle>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  void reset() {
    fighterX = worldW / 2;
    targetFighterX = fighterX;
    lives = 3;
    wave = 1;
    score = 0;
    invulnTimer = 0;
    fireTimer = 0;
    enemyFireTimer = 0.9;
    alienDir = 1;
    animClock = 0;
    turnEnded = false;
    endReason = '';
    bolts.clear();
    particles.clear();
    popups.clear();
    _buildBunkers();
    _spawnWave();
  }

  void _buildBunkers() {
    bunkers.clear();
    const centers = <double>[68, 170, 272];
    for (final cx in centers) {
      for (int r = 0; r < 2; r++) {
        for (int c = 0; c < 4; c++) {
          bunkers.add(
            _BunkerBlock(
              x: cx - 22 + c * 11,
              y: 306 + r * 9,
              w: 10,
              h: 8,
            ),
          );
        }
      }
    }
  }

  void _spawnWave() {
    aliens.clear();
    const rows = 4;
    const cols = 7;
    for (int r = 0; r < rows; r++) {
      final pts = r == 0 ? 30 : (r == 1 ? 20 : 10);
      final color = r == 0
          ? ArcadeColors.violet
          : (r == 1 ? ArcadeColors.amber : ArcadeColors.cyan);
      for (int c = 0; c < cols; c++) {
        aliens.add(
          _AlienUnit(
            row: r,
            col: c,
            x: 42 + c * 38.0,
            y: 44 + r * 30.0,
            points: pts,
            color: color,
          ),
        );
      }
    }
  }

  void setTargetX(double x) {
    targetFighterX = x.clamp(22.0, worldW - 22.0);
  }

  ({bool kill, bool waveClear, bool hit, bool over}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool killed = false;
    bool waveCleared = false;
    bool gotHit = false;
    bool isOver = false;

    if (turnEnded) {
      _stepEffects(dt);
      return (kill: false, waveClear: false, hit: false, over: false);
    }

    animClock += dt;
    if (invulnTimer > 0) invulnTimer = math.max(0, invulnTimer - dt);

    if (isBot) {
      _runBot(dt, difficulty);
    } else {
      fighterX += (targetFighterX - fighterX) * (dt * 18).clamp(0.0, 1.0);
    }

    // Auto-laser
    fireTimer -= dt;
    if (fireTimer <= 0) {
      fireTimer = 0.25;
      bolts.add(_LaserBolt(x: fighterX, y: fighterY - 14, vy: -390, fromPlayer: true));
    }

    // March aliens
    final aliveAliens = aliens.where((a) => a.alive).toList();
    final speedBoost = 1.0 + (28 - aliveAliens.length) * 0.055 + (wave - 1) * 0.2;
    final alienVx = 28 * speedBoost * alienDir;
    bool hitWall = false;
    for (final a in aliveAliens) {
      a.x += alienVx * dt;
      if ((alienDir > 0 && a.x > worldW - 22) || (alienDir < 0 && a.x < 22)) {
        hitWall = true;
      }
    }
    if (hitWall) {
      alienDir = -alienDir;
      for (final a in aliveAliens) {
        a.y += 12;
        if (a.y >= 296) {
          turnEnded = true;
          isOver = true;
          endReason = 'Alien squadron breached defense line!';
        }
      }
    }

    // Enemy plasma fire
    enemyFireTimer -= dt;
    if (enemyFireTimer <= 0 && aliveAliens.isNotEmpty) {
      final interval = (0.95 - wave * 0.1 - (28 - aliveAliens.length) * 0.014)
          .clamp(0.32, 0.95);
      enemyFireTimer = interval;
      // Pick bottom-most alien in a random active column
      final byCol = <int, _AlienUnit>{};
      for (final a in aliveAliens) {
        final prev = byCol[a.col];
        if (prev == null || a.row > prev.row) byCol[a.col] = a;
      }
      final shooters = byCol.values.toList();
      final shooter = shooters[_rng.nextInt(shooters.length)];
      bolts.add(
        _LaserBolt(
          x: shooter.x,
          y: shooter.y + 10,
          vy: 195 + wave * 18.0,
          fromPlayer: false,
        ),
      );
    }

    // Update bolts & collisions
    for (final b in bolts) {
      if (!b.active) continue;
      b.y += b.vy * dt;
      if (b.y < -15 || b.y > worldH + 15) {
        b.active = false;
        continue;
      }

      // Bunkers
      for (final blk in bunkers) {
        if (blk.hp <= 0) continue;
        if (b.x >= blk.x &&
            b.x <= blk.x + blk.w &&
            b.y >= blk.y &&
            b.y <= blk.y + blk.h) {
          blk.hp--;
          b.active = false;
          break;
        }
      }
      if (!b.active) continue;

      if (b.fromPlayer) {
        for (final a in aliveAliens) {
          if ((b.x - a.x).abs() < 13 && (b.y - a.y).abs() < 11) {
            a.alive = false;
            b.active = false;
            score += a.points;
            killed = true;
            for (int i = 0; i < 8; i++) {
              final ang = (i / 8) * math.pi * 2;
              particles.add(
                _NeonParticle(
                  x: a.x,
                  y: a.y,
                  vx: math.cos(ang) * 90,
                  vy: math.sin(ang) * 90,
                  radius: 2.5,
                  color: a.color,
                  maxLife: 0.35,
                ),
              );
            }
            break;
          }
        }
      } else {
        if (invulnTimer <= 0 &&
            (b.x - fighterX).abs() < 14 &&
            (b.y - fighterY).abs() < 12) {
          b.active = false;
          lives--;
          invulnTimer = 0.95;
          gotHit = true;
          for (int i = 0; i < 14; i++) {
            final ang = _rng.nextDouble() * math.pi * 2;
            particles.add(
              _NeonParticle(
                x: fighterX,
                y: fighterY,
                vx: math.cos(ang) * 130,
                vy: math.sin(ang) * 130,
                radius: 3,
                color: ArcadeColors.coral,
                maxLife: 0.45,
              ),
            );
          }
          if (lives <= 0) {
            turnEnded = true;
            isOver = true;
            endReason = 'Starfighter shields depleted on Wave $wave!';
          }
        }
      }
    }
    bolts.removeWhere((b) => !b.active);

    if (!turnEnded && aliens.every((a) => !a.alive)) {
      wave++;
      score += 150;
      waveCleared = true;
      popups.add(
        _FloatingPopup(
          x: worldW / 2,
          y: 160,
          text: 'WAVE CLEAR +150',
          color: ArcadeColors.emerald,
        ),
      );
      _spawnWave();
    }

    _stepEffects(dt);
    return (kill: killed, waveClear: waveCleared, hit: gotHit, over: isOver);
  }

  void _stepEffects(double dt) {
    for (final p in particles) {
      p.step(dt);
    }
    particles.removeWhere((p) => !p.alive);
    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((p) => !p.alive);
  }

  void _runBot(double dt, BotDifficulty difficulty) {
    final maxSpeed = difficulty == BotDifficulty.easy
        ? 145.0
        : difficulty == BotDifficulty.hard
            ? 250.0
            : 370.0;
    final dangerDy = difficulty == BotDifficulty.easy
        ? 85.0
        : difficulty == BotDifficulty.hard
            ? 145.0
            : 195.0;

    final alive = aliens.where((a) => a.alive).toList();
    if (alive.isEmpty) return;

    // Target alien X
    _AlienUnit target = alive.first;
    if (difficulty == BotDifficulty.easy) {
      target = alive[alive.length ~/ 2];
    } else {
      // Pick lowest/closest alien
      double bestScore = -1e9;
      for (final a in alive) {
        final s = a.y - (a.x - fighterX).abs() * 0.3;
        if (s > bestScore) {
          bestScore = s;
          target = a;
        }
      }
    }

    double bestX = target.x;
    double bestEval = -1e9;
    for (double cx = 24; cx <= worldW - 24; cx += 14) {
      double eval = -(cx - target.x).abs() * 0.45;
      for (final b in bolts) {
        if (b.fromPlayer || b.y > fighterY + 8) continue;
        final dy = fighterY - b.y;
        if (dy < dangerDy) {
          final dx = (b.x - cx).abs();
          if (dx < 26) {
            eval -= (26 - dx) * (difficulty == BotDifficulty.superHard ? 14.0 : 8.0);
          }
        }
      }
      if (eval > bestEval) {
        bestEval = eval;
        bestX = cx;
      }
    }

    final move = (bestX - fighterX).clamp(-maxSpeed * dt, maxSpeed * dt);
    fighterX = (fighterX + move).clamp(22.0, worldW - 22.0);
  }
}

class _InvadersPainter extends CustomPainter {
  _InvadersPainter({
    required this.engine,
    required this.playerColor,
  });

  final _InvadersEngine engine;
  final Color playerColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / _InvadersEngine.worldW,
      size.height / _InvadersEngine.worldH,
    );

    // Subtle horizontal scanlines
    final bgLine = Paint()..color = Colors.white.withValues(alpha: 0.03);
    for (double y = 20; y < _InvadersEngine.worldH; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(_InvadersEngine.worldW, y), bgLine);
    }

    // Shield bunkers
    for (final blk in engine.bunkers) {
      if (blk.hp <= 0) continue;
      final alpha = blk.hp == 2 ? 0.85 : 0.4;
      canvas.drawRect(
        Rect.fromLTWH(blk.x, blk.y, blk.w, blk.h),
        Paint()..color = ArcadeColors.emerald.withValues(alpha: alpha),
      );
    }

    // Aliens
    final pulse = math.sin(engine.animClock * 5) * 1.5;
    for (final a in engine.aliens) {
      if (!a.alive) continue;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(a.x, a.y), width: 22, height: 15 + pulse * 0.4),
        const Radius.circular(4),
      );
      canvas.drawRRect(rect, Paint()..color = a.color.withValues(alpha: 0.25));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = a.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
      // Eyes
      canvas.drawCircle(Offset(a.x - 4.5, a.y - 1), 2, Paint()..color = a.color);
      canvas.drawCircle(Offset(a.x + 4.5, a.y - 1), 2, Paint()..color = a.color);
    }

    // Bolts
    for (final b in engine.bolts) {
      final color = b.fromPlayer ? ArcadeColors.cyan : ArcadeColors.coral;
      canvas.drawLine(
        Offset(b.x, b.y - 5),
        Offset(b.x, b.y + 5),
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }

    // Starfighter
    if (!engine.turnEnded) {
      final blinkOff =
          engine.invulnTimer > 0 && ((engine.invulnTimer * 16).floor().isEven);
      if (!blinkOff) {
        final fx = engine.fighterX;
        const fy = _InvadersEngine.fighterY;
        final ship = Path()
          ..moveTo(fx, fy - 14)
          ..lineTo(fx + 15, fy + 10)
          ..lineTo(fx + 5, fy + 6)
          ..lineTo(fx - 5, fy + 6)
          ..lineTo(fx - 15, fy + 10)
          ..close();
        canvas.drawPath(ship, Paint()..color = playerColor.withValues(alpha: 0.3));
        canvas.drawPath(
          ship,
          Paint()
            ..color = playerColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
      }
    }

    _paintParticlesAndPopups(canvas, engine.particles, engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InvadersPainter oldDelegate) => true;
}

class SpaceInvadersScreen extends StatefulWidget {
  const SpaceInvadersScreen({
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
  State<SpaceInvadersScreen> createState() => _SpaceInvadersScreenState();
}

class _SpaceInvadersScreenState extends State<SpaceInvadersScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _InvadersEngine _engine = _InvadersEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.spaceInvaders);
    _match = _TurnMatchState(
      gameId: GameId.spaceInvaders,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount: 2,
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _engine.reset();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.spaceInvaders);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (res.waveClear) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else if (res.kill) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    }
    if (res.hit) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }
    if (res.over) {
      _finishTurn();
    } else {
      setState(() {});
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4500 && !_engine.turnEnded; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    _match.scores[_match.activePlayer] = _engine.score;
    _match.moveCount++;
    _match.lastTurnScore = _engine.score;
    _match.lastTurnReason = _engine.endReason;

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.spaceInvaders,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() => _match.reset(nextVsBot: nextVsBot));
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.spaceInvaders);
    final activeColor = ArcadeColors.playerColor(_match.activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: 2,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) engaging alien wave ${_engine.wave}...'
              : 'Drag starfighter horizontally — auto-laser active!',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      board: _ArcadeCanvasViewport(
        aspectRatio: _InvadersEngine.worldW / _InvadersEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter: _InvadersPainter(engine: _engine, playerColor: activeColor),
        readySubtitle:
            'Sweep your auto-laser fighter behind shield bunkers & clear waves!',
        actionLabel: 'ENGAGE WAVE',
        onStartTurn: _startOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onTapDown: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _InvadersEngine.worldW),
        onPanStart: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _InvadersEngine.worldW),
        onPanUpdate: (pos, sz) =>
            _engine.setTargetX((pos.dx / sz.width) * _InvadersEngine.worldW),
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'WAVE ${_engine.wave} · ${_engine.score} PTS',
            color: activeColor,
            icon: Icons.rocket_launch_rounded,
          ),
          _CanvasHudPill(
            label: 'HP ${'♥' * _engine.lives}',
            color: ArcadeColors.coral,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. ASTEROID BLASTER (Turret Blaster — GameId.asteroidBlaster)
// ============================================================================

class _AsteroidRock {
  _AsteroidRock({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.hp,
    required this.maxHp,
    required this.radius,
    required this.seed,
  });

  double x;
  double y;
  double vx;
  double vy;
  int hp;
  final int maxHp;
  double radius;
  double rot = 0;
  final int seed;
}

class _TurretShot {
  _TurretShot({required this.x, required this.y, required this.vx, required this.vy});
  double x;
  double y;
  double vx;
  double vy;
  bool active = true;
}

class _TurretEngine {
  static const double worldW = 360;
  static const double worldH = 380;
  static const double cx = 180;
  static const double cy = 190;
  static const double coreRadius = 30;

  final math.Random _rng = math.Random();
  double turretAngle = -math.pi / 2;
  int coreHp = 3;
  int score = 0;
  int streak = 0;
  double turnElapsed = 0;
  double spawnTimer = 0.6;
  double fireCooldown = 0;
  double corePulse = 0;
  bool destroyed = false;

  final List<_AsteroidRock> rocks = <_AsteroidRock>[];
  final List<_TurretShot> shots = <_TurretShot>[];
  final List<_NeonParticle> particles = <_NeonParticle>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  void reset() {
    turretAngle = -math.pi / 2;
    coreHp = 3;
    score = 0;
    streak = 0;
    turnElapsed = 0;
    spawnTimer = 0.55;
    fireCooldown = 0;
    corePulse = 0;
    destroyed = false;
    rocks.clear();
    shots.clear();
    particles.clear();
    popups.clear();
  }

  bool aimAndFire(double tx, double ty) {
    if (destroyed || fireCooldown > 0) return false;
    turretAngle = math.atan2(ty - cy, tx - cx);
    fireCooldown = 0.13;
    const shotSpeed = 500.0;
    shots.add(
      _TurretShot(
        x: cx + math.cos(turretAngle) * 20,
        y: cy + math.sin(turretAngle) * 20,
        vx: math.cos(turretAngle) * shotSpeed,
        vy: math.sin(turretAngle) * shotSpeed,
      ),
    );
    return true;
  }

  ({bool hitRock, bool coreHit, bool over}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool hitRock = false;
    bool coreHit = false;
    bool isOver = false;

    if (destroyed) {
      _stepEffects(dt);
      return (hitRock: false, coreHit: false, over: false);
    }

    turnElapsed += dt;
    if (fireCooldown > 0) fireCooldown = math.max(0, fireCooldown - dt);
    if (corePulse > 0) corePulse = math.max(0, corePulse - dt);

    if (isBot) {
      _runBot(difficulty);
    }

    spawnTimer -= dt;
    if (spawnTimer <= 0) {
      _spawnRock();
      final rate = (1.15 - turnElapsed * 0.022).clamp(0.36, 1.15);
      spawnTimer = rate + _rng.nextDouble() * 0.25;
    }

    for (final s in shots) {
      if (!s.active) continue;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      if (s.x < -20 || s.x > worldW + 20 || s.y < -20 || s.y > worldH + 20) {
        s.active = false;
        streak = 0;
        continue;
      }

      for (final r in rocks) {
        if (r.hp <= 0) continue;
        if (hypot(s.x - r.x, s.y - r.y) <= r.radius + 5) {
          s.active = false;
          r.hp--;
          hitRock = true;
          if (r.hp <= 0) {
            streak++;
            final basePts = r.maxHp == 3 ? 45 : (r.maxHp == 2 ? 25 : 15);
            final bonus = streak >= 5 ? 10 : 0;
            score += basePts + bonus;
            popups.add(
              _FloatingPopup(
                x: r.x,
                y: r.y,
                text: bonus > 0 ? '+${basePts + bonus}★' : '+$basePts',
                color: ArcadeColors.amber,
              ),
            );
            for (int i = 0; i < 12; i++) {
              final a = (i / 12) * math.pi * 2;
              particles.add(
                _NeonParticle(
                  x: r.x,
                  y: r.y,
                  vx: math.cos(a) * 115,
                  vy: math.sin(a) * 115,
                  radius: 2.8,
                  color: r.maxHp == 3 ? ArcadeColors.coral : ArcadeColors.amber,
                  maxLife: 0.4,
                ),
              );
            }
          } else {
            r.radius *= 0.85;
          }
          break;
        }
      }
    }
    shots.removeWhere((s) => !s.active);
    rocks.removeWhere((r) => r.hp <= 0);

    for (final r in rocks) {
      r.x += r.vx * dt;
      r.y += r.vy * dt;
      r.rot += dt * 1.4;
      if (hypot(r.x - cx, r.y - cy) <= coreRadius + r.radius - 3) {
        r.hp = 0;
        coreHp--;
        streak = 0;
        coreHit = true;
        corePulse = 0.5;
        for (int i = 0; i < 16; i++) {
          final a = (i / 16) * math.pi * 2;
          particles.add(
            _NeonParticle(
              x: cx + math.cos(a) * coreRadius,
              y: cy + math.sin(a) * coreRadius,
              vx: math.cos(a) * 90,
              vy: math.sin(a) * 90,
              radius: 3.2,
              color: ArcadeColors.coral,
              maxLife: 0.45,
            ),
          );
        }
        if (coreHp <= 0) {
          destroyed = true;
          isOver = true;
          break;
        }
      }
    }
    rocks.removeWhere((r) => r.hp <= 0);
    _stepEffects(dt);

    return (hitRock: hitRock, coreHit: coreHit, over: isOver);
  }

  void _stepEffects(double dt) {
    for (final p in particles) {
      p.step(dt);
    }
    particles.removeWhere((p) => !p.alive);
    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((p) => !p.alive);
  }

  void _spawnRock() {
    final angle = _rng.nextDouble() * math.pi * 2;
    const spawnDist = 230.0;
    final sx = cx + math.cos(angle) * spawnDist;
    final sy = cy + math.sin(angle) * spawnDist;
    final speed = 54 + turnElapsed * 2.1 + _rng.nextDouble() * 34;
    final hpRoll = _rng.nextDouble();
    final hp = turnElapsed > 12 && hpRoll < 0.25
        ? 3
        : (hpRoll < 0.55 ? 2 : 1);
    final dirToCenter = math.atan2(cy - sy, cx - sx) + (_rng.nextDouble() - 0.5) * 0.14;

    rocks.add(
      _AsteroidRock(
        x: sx,
        y: sy,
        vx: math.cos(dirToCenter) * speed,
        vy: math.sin(dirToCenter) * speed,
        hp: hp,
        maxHp: hp,
        radius: 11 + hp * 4.5,
        seed: _rng.nextInt(100),
      ),
    );
  }

  void _runBot(BotDifficulty difficulty) {
    if (rocks.isEmpty) return;
    final botCooldown = difficulty == BotDifficulty.easy
        ? 0.44
        : difficulty == BotDifficulty.hard
            ? 0.22
            : 0.14;
    if (fireCooldown > 0) return;
    // Slight gate on easy/hard cadence using turnElapsed check
    if (difficulty != BotDifficulty.superHard &&
        _rng.nextDouble() > (difficulty == BotDifficulty.easy ? 0.22 : 0.55)) {
      return;
    }

    _AsteroidRock target = rocks.first;
    if (difficulty == BotDifficulty.easy) {
      target = rocks[_rng.nextInt(rocks.length)];
    } else {
      double minTime = double.infinity;
      for (final r in rocks) {
        final dist = hypot(r.x - cx, r.y - cy) - coreRadius;
        final spd = hypot(r.vx, r.vy).clamp(1.0, 999.0);
        final t = dist / spd;
        if (t < minTime) {
          minTime = t;
          target = r;
        }
      }
    }

    double tx = target.x;
    double ty = target.y;
    if (difficulty == BotDifficulty.superHard) {
      final dist = hypot(tx - cx, ty - cy);
      final flightT = dist / 500.0;
      tx += target.vx * flightT;
      ty += target.vy * flightT;
    }

    final noise = difficulty == BotDifficulty.easy
        ? (_rng.nextDouble() - 0.5) * 0.5
        : difficulty == BotDifficulty.hard
            ? (_rng.nextDouble() - 0.5) * 0.13
            : 0.0;
    final ang = math.atan2(ty - cy, tx - cx) + noise;
    aimAndFire(cx + math.cos(ang) * 80, cy + math.sin(ang) * 80);
    if (difficulty == BotDifficulty.easy) fireCooldown = botCooldown;
  }
}

class _TurretPainter extends CustomPainter {
  _TurretPainter({
    required this.engine,
    required this.playerColor,
  });

  final _TurretEngine engine;
  final Color playerColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / _TurretEngine.worldW,
      size.height / _TurretEngine.worldH,
    );

    const center = Offset(_TurretEngine.cx, _TurretEngine.cy);
    // Radar rings
    final ringPaint = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.09)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final r in <double>[75, 130, 185]) {
      canvas.drawCircle(center, r, ringPaint);
    }

    // Core defense ring with HP segments
    for (int i = 0; i < 3; i++) {
      final active = i < engine.coreHp;
      final segColor = engine.corePulse > 0
          ? ArcadeColors.coral
          : (active ? playerColor : ArcadeColors.textMuted.withValues(alpha: 0.25));
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: _TurretEngine.coreRadius),
        (i * 2 * math.pi / 3) + 0.12,
        (2 * math.pi / 3) - 0.24,
        false,
        Paint()
          ..color = segColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // Center cannon barrel
    canvas.save();
    canvas.translate(_TurretEngine.cx, _TurretEngine.cy);
    canvas.rotate(engine.turretAngle);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, -4.5, 22, 9),
        const Radius.circular(3),
      ),
      Paint()..color = playerColor,
    );
    canvas.drawCircle(Offset.zero, 11, Paint()..color = ArcadeColors.bgElevated);
    canvas.drawCircle(
      Offset.zero,
      11,
      Paint()
        ..color = playerColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.restore();

    // Shots
    for (final s in engine.shots) {
      canvas.drawCircle(
        Offset(s.x, s.y),
        4,
        Paint()..color = ArcadeColors.cyan,
      );
    }

    // Asteroids
    for (final r in engine.rocks) {
      final color = r.maxHp == 3
          ? ArcadeColors.coral
          : (r.maxHp == 2 ? ArcadeColors.amber : ArcadeColors.violet);
      final path = Path();
      const verts = 7;
      for (int i = 0; i < verts; i++) {
        final a = r.rot + (i / verts) * math.pi * 2;
        final wob = 0.8 + ((r.seed + i * 2) % 4) * 0.08;
        final pt = Offset(
          r.x + math.cos(a) * r.radius * wob,
          r.y + math.sin(a) * r.radius * wob,
        );
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.26));
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    _paintParticlesAndPopups(canvas, engine.particles, engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TurretPainter oldDelegate) => true;
}

class AsteroidBlasterScreen extends StatefulWidget {
  const AsteroidBlasterScreen({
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
  State<AsteroidBlasterScreen> createState() => _AsteroidBlasterScreenState();
}

class _AsteroidBlasterScreenState extends State<AsteroidBlasterScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _TurretEngine _engine = _TurretEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.asteroidBlaster);
    _match = _TurnMatchState(
      gameId: GameId.asteroidBlaster,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount: 2,
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.asteroidBlaster);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (res.hitRock) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    }
    if (res.coreHit) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }
    if (res.over) {
      _finishTurn();
    } else {
      setState(() {});
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4500 && !_engine.destroyed; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    _match.scores[_match.activePlayer] = _engine.score;
    _match.moveCount++;
    _match.lastTurnScore = _engine.score;
    _match.lastTurnReason =
        'Core breached after ${_engine.turnElapsed.toStringAsFixed(1)}s defense!';

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.asteroidBlaster,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() => _match.reset(nextVsBot: nextVsBot));
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.asteroidBlaster);
    final activeColor = ArcadeColors.playerColor(_match.activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: 2,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) targeting incoming comets...'
              : 'Tap anywhere around the ring to aim & fire plasma!',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      board: _ArcadeCanvasViewport(
        aspectRatio: _TurretEngine.worldW / _TurretEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter: _TurretPainter(engine: _engine, playerColor: activeColor),
        readySubtitle:
            'Tap 360° around your center turret to intercept incoming asteroids!',
        actionLabel: 'ARM TURRET',
        onStartTurn: _startOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onTapDown: (pos, sz) {
          final wx = (pos.dx / sz.width) * _TurretEngine.worldW;
          final wy = (pos.dy / sz.height) * _TurretEngine.worldH;
          if (_engine.aimAndFire(wx, wy)) {
            ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
          }
        },
        onPanUpdate: (pos, sz) {
          final wx = (pos.dx / sz.width) * _TurretEngine.worldW;
          final wy = (pos.dy / sz.height) * _TurretEngine.worldH;
          if (_engine.aimAndFire(wx, wy)) {
            ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
          }
        },
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'SCORE ${_engine.score}',
            color: activeColor,
            icon: Icons.gps_fixed_rounded,
          ),
          _CanvasHudPill(
            label: 'CORE ${'●' * _engine.coreHp}${'○' * (3 - _engine.coreHp)}',
            color: ArcadeColors.coral,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 5. STACK TOWER (Stack Tower — GameId.stackTower)
// ============================================================================

class _PlacedSlab {
  _PlacedSlab({
    required this.x,
    required this.width,
    required this.y,
    required this.color,
    this.perfect = false,
  });

  final double x;
  final double width;
  final double y;
  final Color color;
  final bool perfect;
}

class _FallingSlice {
  _FallingSlice({
    required this.x,
    required this.y,
    required this.width,
    required this.vx,
    required this.vy,
    required this.rotSpeed,
    required this.color,
  });

  double x;
  double y;
  double width;
  double vx;
  double vy;
  double rot = 0;
  double rotSpeed;
  final Color color;
}

class _StackEngine {
  static const double worldW = 330;
  static const double worldH = 400;
  static const double slabH = 18;
  static const double baseY = 358;
  static const double initWidth = 148;

  final math.Random _rng = math.Random();
  final List<_PlacedSlab> stack = <_PlacedSlab>[];
  final List<_FallingSlice> slices = <_FallingSlice>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  double activeX = 91;
  double activeW = initWidth;
  double activeDir = 1;
  double speed = 145;
  double cameraY = 0;
  double targetCameraY = 0;
  double comboGlowTimer = 0;
  int combo = 0;
  int score = 0;
  bool missed = false;

  // Bot planning per floor
  double _botTargetX = 91;
  bool _botArmed = false;

  static const List<Color> _palette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.emerald,
    ArcadeColors.amber,
    ArcadeColors.coral,
    ArcadeColors.violet,
  ];

  int get floors => stack.length - 1;

  void reset({BotDifficulty difficulty = BotDifficulty.hard}) {
    stack
      ..clear()
      ..add(
        _PlacedSlab(
          x: (worldW - initWidth) / 2,
          width: initWidth,
          y: baseY,
          color: _palette[0],
        ),
      );
    slices.clear();
    popups.clear();
    activeW = initWidth;
    activeX = 16;
    activeDir = 1;
    speed = 145;
    cameraY = 0;
    targetCameraY = 0;
    comboGlowTimer = 0;
    combo = 0;
    score = 0;
    missed = false;
    _planBotTarget(difficulty);
  }

  void _planBotTarget(BotDifficulty difficulty) {
    final top = stack.last;
    _botArmed = false;
    double errFrac;
    if (difficulty == BotDifficulty.easy) {
      errFrac = (0.16 + _rng.nextDouble() * 0.16) * (_rng.nextBool() ? 1 : -1);
    } else if (difficulty == BotDifficulty.hard) {
      errFrac = _rng.nextDouble() < 0.28
          ? 0.015
          : (0.045 + _rng.nextDouble() * 0.08) * (_rng.nextBool() ? 1 : -1);
    } else {
      final floorFactor = (floors > 20) ? 0.07 : 0.03;
      errFrac = _rng.nextDouble() < 0.62
          ? (_rng.nextDouble() - 0.5) * 0.02
          : (_rng.nextDouble() - 0.5) * floorFactor;
    }
    _botTargetX = (top.x + top.width * errFrac).clamp(12.0, worldW - activeW - 12.0);
  }

  /// Drops the sliding slab; returns `('perfect'|'trim'|'miss')`.
  String drop({BotDifficulty difficulty = BotDifficulty.hard}) {
    if (missed) return 'miss';
    final top = stack.last;
    final nextY = top.y - slabH;
    final color = _palette[stack.length % _palette.length];
    final delta = activeX - top.x;

    if (delta.abs() <= 5.5) {
      // Exact alignment combo!
      combo++;
      final grownW =
          (combo >= 5 && top.width < initWidth) ? math.min(initWidth, top.width + 8) : top.width;
      final snappedX = top.x - (grownW - top.width) / 2;
      stack.add(
        _PlacedSlab(
          x: snappedX,
          width: grownW,
          y: nextY,
          color: color,
          perfect: true,
        ),
      );
      activeW = grownW;
      comboGlowTimer = 0.5;
      final pts = 10 + combo * 5;
      score += pts;
      popups.add(
        _FloatingPopup(
          x: snappedX + grownW / 2,
          y: nextY - 12,
          text: combo > 1 ? '${combo}x PERFECT +$pts' : 'PERFECT +$pts',
          color: ArcadeColors.amber,
        ),
      );
      _spawnNextSlab(difficulty);
      return 'perfect';
    }

    final overlapLeft = math.max(activeX, top.x);
    final overlapRight = math.min(activeX + activeW, top.x + top.width);
    final overlapW = overlapRight - overlapLeft;

    if (overlapW <= 1.5) {
      missed = true;
      slices.add(
        _FallingSlice(
          x: activeX,
          y: nextY,
          width: activeW,
          vx: activeDir * 45,
          vy: 20,
          rotSpeed: activeDir * 2.8,
          color: color,
        ),
      );
      return 'miss';
    }

    // Trim overhang cleanly
    combo = 0;
    score += 10;
    stack.add(
      _PlacedSlab(
        x: overlapLeft,
        width: overlapW,
        y: nextY,
        color: color,
      ),
    );
    final overhangW = activeW - overlapW;
    final overhangX = activeX < top.x ? activeX : overlapRight;
    final overhangDir = activeX < top.x ? -1.0 : 1.0;
    slices.add(
      _FallingSlice(
        x: overhangX,
        y: nextY,
        width: overhangW,
        vx: overhangDir * 55,
        vy: -20,
        rotSpeed: overhangDir * 3.5,
        color: color,
      ),
    );
    activeW = overlapW;
    _spawnNextSlab(difficulty);
    return 'trim';
  }

  void _spawnNextSlab(BotDifficulty difficulty) {
    final fromLeft = stack.length.isOdd;
    activeX = fromLeft ? 12 : worldW - activeW - 12;
    activeDir = fromLeft ? 1 : -1;
    speed = (145 + floors * 10.5).clamp(145.0, 365.0);
    targetCameraY = math.max(0.0, (floors - 9) * slabH);
    _planBotTarget(difficulty);
  }

  String? step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    cameraY += (targetCameraY - cameraY) * (dt * 6).clamp(0.0, 1.0);
    if (comboGlowTimer > 0) comboGlowTimer = math.max(0, comboGlowTimer - dt);

    for (final sl in slices) {
      sl.vy += 420 * dt;
      sl.x += sl.vx * dt;
      sl.y += sl.vy * dt;
      sl.rot += sl.rotSpeed * dt;
    }
    slices.removeWhere((sl) => sl.y - cameraY > worldH + 60);

    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((p) => !p.alive);

    if (missed) return null;

    final prevX = activeX;
    activeX += activeDir * speed * dt;
    if (activeX <= 10) {
      activeX = 10;
      activeDir = 1;
      _botArmed = true;
    } else if (activeX + activeW >= worldW - 10) {
      activeX = worldW - 10 - activeW;
      activeDir = -1;
      _botArmed = true;
    }

    if (isBot) {
      if ((activeX - stack.last.x).abs() > 22) _botArmed = true;
      if (_botArmed &&
          ((prevX <= _botTargetX && activeX >= _botTargetX) ||
              (prevX >= _botTargetX && activeX <= _botTargetX))) {
        return drop(difficulty: difficulty);
      }
    }
    return null;
  }
}

class _StackPainter extends CustomPainter {
  _StackPainter({required this.engine});

  final _StackEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / _StackEngine.worldW,
      size.height / _StackEngine.worldH,
    );
    canvas.translate(0, engine.cameraY);

    // Subtle elevation markers
    final markerPaint = Paint()..color = Colors.white.withValues(alpha: 0.06);
    for (int f = 5; f < engine.floors + 15; f += 5) {
      final y = _StackEngine.baseY - f * _StackEngine.slabH;
      canvas.drawLine(Offset(14, y), Offset(_StackEngine.worldW - 14, y), markerPaint);
    }

    // Stacked slabs
    for (final s in engine.stack) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(s.x, s.y, s.width, _StackEngine.slabH - 1.5),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = s.color.withValues(alpha: 0.35));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      if (s.perfect && engine.comboGlowTimer > 0 && s == engine.stack.last) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(s.x - 4, s.y - 3, s.width + 8, _StackEngine.slabH + 5),
            const Radius.circular(5),
          ),
          Paint()
            ..color = ArcadeColors.amber.withValues(alpha: engine.comboGlowTimer * 1.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }

    // Active sliding slab
    if (!engine.missed) {
      final top = engine.stack.last;
      final activeY = top.y - _StackEngine.slabH;
      final activeColor =
          _StackEngine._palette[engine.stack.length % _StackEngine._palette.length];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(engine.activeX, activeY, engine.activeW, _StackEngine.slabH - 1.5),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = activeColor.withValues(alpha: 0.48));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = ArcadeColors.textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Falling overhang slices
    for (final sl in engine.slices) {
      canvas.save();
      canvas.translate(sl.x + sl.width / 2, sl.y + _StackEngine.slabH / 2);
      canvas.rotate(sl.rot);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: sl.width,
          height: _StackEngine.slabH - 2,
        ),
        Paint()..color = sl.color.withValues(alpha: 0.6),
      );
      canvas.restore();
    }

    _paintParticlesAndPopups(canvas, const <_NeonParticle>[], engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StackPainter oldDelegate) => true;
}

class StackTowerScreen extends StatefulWidget {
  const StackTowerScreen({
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
  State<StackTowerScreen> createState() => _StackTowerScreenState();
}

class _StackTowerScreenState extends State<StackTowerScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _StackEngine _engine = _StackEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.stackTower);
    _match = _TurnMatchState(
      gameId: GameId.stackTower,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount:
          (cfg?.vsBot ?? false) ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _engine.reset(difficulty: diff);
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.stackTower);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final outcome = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (outcome != null) {
      _handleDropOutcome(outcome);
    } else {
      setState(() {});
    }
  }

  void _handleDropOutcome(String outcome) {
    if (outcome == 'perfect') {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {});
    } else if (outcome == 'trim') {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {});
    } else {
      _finishTurn();
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset(difficulty: _match.difficulty);
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset(difficulty: _match.difficulty);
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4500 && !_engine.missed; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    final score = _engine.score;
    _match.scores[_match.activePlayer] = score;
    _match.moveCount++;
    _match.lastTurnScore = score;
    _match.lastTurnReason = 'Tower reached ${_engine.floors} floors!';

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.stackTower,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    _botLaunchTimer?.cancel();
    setState(() {
      _match.reset(nextVsBot: nextVsBot, nextPlayerCount: nextPlayerCount);
      _engine.reset(difficulty: _match.difficulty);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.stackTower);
    final activeColor = ArcadeColors.playerColor(
        _match.activePlayer % ArcadeColors.playerColors.length);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: _match.playerCount,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) timing slab drops...'
              : 'Tap right when the moving slab aligns above the tower!',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      onChangePlayerCount: (c) => _restart(nextPlayerCount: c),
      board: _ArcadeCanvasViewport(
        aspectRatio: _StackEngine.worldW / _StackEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter: _StackPainter(engine: _engine),
        readySubtitle:
            'Tap to drop each sliding slab. Exact hits build glowing combo streaks!',
        actionLabel: 'BUILD TOWER',
        onStartTurn: _startOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onTapDown: (_, __) {
          final outcome = _engine.drop(difficulty: _match.difficulty);
          _handleDropOutcome(outcome);
        },
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'FLOOR ${_engine.floors} · ${_engine.score} PTS',
            color: activeColor,
            icon: Icons.layers_rounded,
          ),
          if (_engine.combo > 0)
            _CanvasHudPill(
              label: '${_engine.combo}× COMBO',
              color: ArcadeColors.amber,
              icon: Icons.auto_awesome_rounded,
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 6. FRUIT SLICE (Neon Slice — GameId.fruitSlice)
// ============================================================================

class _AirOrb {
  _AirOrb({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.points,
    required this.color,
    required this.isBomb,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double radius;
  final int points;
  final Color color;
  final bool isBomb;
  bool sliced = false;
}

class _SlicedHalf {
  _SlicedHalf({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.color,
    required this.angle,
    required this.rotSpeed,
    required this.topHalf,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double radius;
  final Color color;
  double angle;
  final double rotSpeed;
  final bool topHalf;
}

class _TrailPoint {
  _TrailPoint(this.pos, this.life);
  final Offset pos;
  double life;
}

class _SliceEngine {
  static const double worldW = 340;
  static const double worldH = 400;
  static const double roundSeconds = 25.0;

  final math.Random _rng = math.Random();
  double timeRemaining = roundSeconds;
  int score = 0;
  double spawnTimer = 0.35;
  double bombFlash = 0;
  int swipeComboCount = 0;
  double swipeComboWindow = 0;
  Offset? _lastPanPos;
  Offset botCursor = const Offset(170, 260);
  bool roundEnded = false;

  final List<_AirOrb> orbs = <_AirOrb>[];
  final List<_SlicedHalf> halves = <_SlicedHalf>[];
  final List<_TrailPoint> trail = <_TrailPoint>[];
  final List<_NeonParticle> particles = <_NeonParticle>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  void reset() {
    timeRemaining = roundSeconds;
    score = 0;
    spawnTimer = 0.3;
    bombFlash = 0;
    swipeComboCount = 0;
    swipeComboWindow = 0;
    _lastPanPos = null;
    botCursor = const Offset(170, 260);
    roundEnded = false;
    orbs.clear();
    halves.clear();
    trail.clear();
    particles.clear();
    popups.clear();
  }

  void startSwipe(Offset pos) {
    _lastPanPos = pos;
    trail.add(_TrailPoint(pos, 0.18));
    swipeComboCount = 0;
    swipeComboWindow = 0.34;
  }

  ({bool slicedFruit, bool hitBomb, bool combo}) moveSwipe(Offset pos) {
    final prev = _lastPanPos ?? pos;
    _lastPanPos = pos;
    trail.add(_TrailPoint(pos, 0.18));
    return _sliceSegment(prev, pos);
  }

  void endSwipe() {
    _lastPanPos = null;
  }

  ({bool slicedFruit, bool hitBomb, bool combo}) _sliceSegment(
      Offset a, Offset b) {
    bool hitFruit = false;
    bool hitBomb = false;
    bool comboTriggered = false;

    for (final orb in orbs) {
      if (orb.sliced) continue;
      if (_segCircleDist(a, b, Offset(orb.x, orb.y)) <= orb.radius + 4) {
        orb.sliced = true;
        if (orb.isBomb) {
          score = math.max(0, score - 30);
          swipeComboCount = 0;
          bombFlash = 0.45;
          hitBomb = true;
          popups.add(
            _FloatingPopup(
              x: orb.x,
              y: orb.y,
              text: 'BOMB -30!',
              color: ArcadeColors.coral,
            ),
          );
          for (int i = 0; i < 18; i++) {
            final ang = (i / 18) * math.pi * 2;
            particles.add(
              _NeonParticle(
                x: orb.x,
                y: orb.y,
                vx: math.cos(ang) * 165,
                vy: math.sin(ang) * 165,
                radius: 3.5,
                color: ArcadeColors.coral,
                maxLife: 0.48,
              ),
            );
          }
        } else {
          hitFruit = true;
          score += orb.points;
          swipeComboCount++;
          swipeComboWindow = 0.32;
          final sliceAng = math.atan2(b.dy - a.dy, b.dx - a.dx);
          halves.addAll(<_SlicedHalf>[
            _SlicedHalf(
              x: orb.x,
              y: orb.y,
              vx: orb.vx - 45,
              vy: orb.vy - 20,
              radius: orb.radius,
              color: orb.color,
              angle: sliceAng,
              rotSpeed: -3.2,
              topHalf: true,
            ),
            _SlicedHalf(
              x: orb.x,
              y: orb.y,
              vx: orb.vx + 45,
              vy: orb.vy - 20,
              radius: orb.radius,
              color: orb.color,
              angle: sliceAng,
              rotSpeed: 3.2,
              topHalf: false,
            ),
          ]);
          for (int i = 0; i < 10; i++) {
            final ang = _rng.nextDouble() * math.pi * 2;
            particles.add(
              _NeonParticle(
                x: orb.x,
                y: orb.y,
                vx: math.cos(ang) * 120,
                vy: math.sin(ang) * 120,
                radius: 2.8,
                color: orb.color,
                maxLife: 0.4,
              ),
            );
          }
          if (swipeComboCount >= 3) {
            const comboBonus = 15;
            score += comboBonus;
            comboTriggered = true;
            popups.add(
              _FloatingPopup(
                x: orb.x,
                y: orb.y - 16,
                text: '${swipeComboCount}× COMBO +$comboBonus',
                color: ArcadeColors.amber,
              ),
            );
          } else {
            popups.add(
              _FloatingPopup(
                x: orb.x,
                y: orb.y - 10,
                text: '+${orb.points}',
                color: orb.color,
              ),
            );
          }
        }
      }
    }
    orbs.removeWhere((o) => o.sliced);
    return (slicedFruit: hitFruit, hitBomb: hitBomb, combo: comboTriggered);
  }

  double _segCircleDist(Offset a, Offset b, Offset c) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 < 0.0001) return (c - a).distance;
    final t = (((c.dx - a.dx) * ab.dx + (c.dy - a.dy) * ab.dy) / len2)
        .clamp(0.0, 1.0);
    final proj = Offset(a.dx + t * ab.dx, a.dy + t * ab.dy);
    return (c - proj).distance;
  }

  ({bool slicedFruit, bool hitBomb, bool combo, bool over}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool slicedFruit = false;
    bool hitBomb = false;
    bool combo = false;

    if (roundEnded) {
      _stepVisuals(dt);
      return (slicedFruit: false, hitBomb: false, combo: false, over: false);
    }

    timeRemaining = math.max(0, timeRemaining - dt);
    if (bombFlash > 0) bombFlash = math.max(0, bombFlash - dt);
    if (swipeComboWindow > 0) {
      swipeComboWindow -= dt;
      if (swipeComboWindow <= 0) swipeComboCount = 0;
    }

    spawnTimer -= dt;
    if (spawnTimer <= 0) {
      _spawnVolley();
      spawnTimer = 1.05 + _rng.nextDouble() * 0.65;
    }

    for (final o in orbs) {
      o.vy += 470 * dt;
      o.x += o.vx * dt;
      o.y += o.vy * dt;
    }
    orbs.removeWhere((o) => o.y > worldH + 45 && o.vy > 0);

    if (isBot) {
      final res = _runBot(dt, difficulty);
      slicedFruit = res.slicedFruit;
      hitBomb = res.hitBomb;
      combo = res.combo;
    }

    for (final h in halves) {
      h.vy += 520 * dt;
      h.x += h.vx * dt;
      h.y += h.vy * dt;
      h.angle += h.rotSpeed * dt;
    }
    halves.removeWhere((h) => h.y > worldH + 50);

    _stepVisuals(dt);

    if (timeRemaining <= 0) {
      roundEnded = true;
      return (
        slicedFruit: slicedFruit,
        hitBomb: hitBomb,
        combo: combo,
        over: true,
      );
    }
    return (
      slicedFruit: slicedFruit,
      hitBomb: hitBomb,
      combo: combo,
      over: false,
    );
  }

  void _stepVisuals(double dt) {
    for (final t in trail) {
      t.life -= dt;
    }
    trail.removeWhere((t) => t.life <= 0);
    for (final p in particles) {
      p.step(dt, gravity: 240);
    }
    particles.removeWhere((p) => !p.alive);
    for (final pop in popups) {
      pop.step(dt);
    }
    popups.removeWhere((p) => !p.alive);
  }

  void _spawnVolley() {
    final count = 2 + _rng.nextInt(3);
    for (int i = 0; i < count; i++) {
      final isBomb = _rng.nextDouble() < 0.2;
      final sx = 45 + _rng.nextDouble() * (worldW - 90);
      final targetX = worldW * (0.25 + _rng.nextDouble() * 0.5);
      final vy = -(470 + _rng.nextDouble() * 115);
      final vx = (targetX - sx) * 0.72;
      final kind = _rng.nextInt(4);
      final color = isBomb
          ? ArcadeColors.coral
          : kind == 0
              ? ArcadeColors.cyan
              : kind == 1
                  ? ArcadeColors.emerald
                  : kind == 2
                      ? ArcadeColors.amber
                      : ArcadeColors.violet;
      final pts = kind == 2 ? 20 : (kind == 1 ? 15 : 10);
      orbs.add(
        _AirOrb(
          x: sx,
          y: worldH + 22,
          vx: vx,
          vy: vy,
          radius: isBomb ? 17 : 18 + _rng.nextDouble() * 4,
          points: pts,
          color: color,
          isBomb: isBomb,
        ),
      );
    }
  }

  ({bool slicedFruit, bool hitBomb, bool combo}) _runBot(
    double dt,
    BotDifficulty difficulty,
  ) {
    final fruits = orbs.where((o) => !o.isBomb && o.y < worldH - 12).toList();
    if (fruits.isEmpty) return (slicedFruit: false, hitBomb: false, combo: false);

    final speed = difficulty == BotDifficulty.easy
        ? 360.0
        : difficulty == BotDifficulty.hard
            ? 680.0
            : 1050.0;
    final bombSafeDist = difficulty == BotDifficulty.easy
        ? 18.0
        : difficulty == BotDifficulty.hard
            ? 42.0
            : 58.0;

    // Pick highest priority safe fruit
    _AirOrb? target;
    double bestVal = -1e9;
    for (final f in fruits) {
      double val = 260 - (Offset(f.x, f.y) - botCursor).distance;
      for (final b in orbs.where((o) => o.isBomb)) {
        final d = hypot(b.x - f.x, b.y - f.y);
        if (d < bombSafeDist) {
          val -= (bombSafeDist - d) * 18;
        }
      }
      if (difficulty == BotDifficulty.superHard) {
        // Prefer fruit clusters for multi-slice combos!
        for (final other in fruits) {
          if (other != f && hypot(other.x - f.x, other.y - f.y) < 75) {
            val += 55;
          }
        }
      }
      if (val > bestVal) {
        bestVal = val;
        target = f;
      }
    }
    if (target == null) return (slicedFruit: false, hitBomb: false, combo: false);

    final prev = botCursor;
    final toTarget = Offset(target.x, target.y) - prev;
    final dist = toTarget.distance;
    if (dist > 1) {
      final stepLen = math.min(dist, speed * dt);
      var next = prev + (toTarget / dist) * stepLen;

      // Deflect around nearby bombs on Hard/SuperHard
      if (difficulty != BotDifficulty.easy) {
        for (final b in orbs.where((o) => o.isBomb)) {
          final away = next - Offset(b.x, b.y);
          if (away.distance < bombSafeDist && away.distance > 0.1) {
            next = Offset(b.x, b.y) + (away / away.distance) * bombSafeDist;
          }
        }
      }

      botCursor = next;
      trail.add(_TrailPoint(botCursor, 0.18));
      if (swipeComboWindow <= 0) swipeComboCount = 0;
      return _sliceSegment(prev, botCursor);
    }
    return (slicedFruit: false, hitBomb: false, combo: false);
  }
}

class _SlicePainter extends CustomPainter {
  _SlicePainter({required this.engine});

  final _SliceEngine engine;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / _SliceEngine.worldW,
      size.height / _SliceEngine.worldH,
    );

    if (engine.bombFlash > 0) {
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, _SliceEngine.worldW, _SliceEngine.worldH),
        Paint()..color = ArcadeColors.coral.withValues(alpha: engine.bombFlash * 0.45),
      );
    }

    // Orbs & bombs
    for (final o in engine.orbs) {
      canvas.drawCircle(
        Offset(o.x, o.y),
        o.radius + 4,
        Paint()..color = o.color.withValues(alpha: 0.16),
      );
      canvas.drawCircle(
        Offset(o.x, o.y),
        o.radius,
        Paint()..color = o.color.withValues(alpha: 0.34),
      );
      canvas.drawCircle(
        Offset(o.x, o.y),
        o.radius,
        Paint()
          ..color = o.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      if (o.isBomb) {
        final xPaint = Paint()
          ..color = ArcadeColors.textPrimary
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(o.x - 6, o.y - 6), Offset(o.x + 6, o.y + 6), xPaint);
        canvas.drawLine(Offset(o.x + 6, o.y - 6), Offset(o.x - 6, o.y + 6), xPaint);
      }
    }

    // Sliced halves
    for (final h in engine.halves) {
      canvas.save();
      canvas.translate(h.x, h.y);
      canvas.rotate(h.angle);
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: h.radius),
        h.topHalf ? math.pi : 0,
        math.pi,
        true,
        Paint()..color = h.color.withValues(alpha: 0.55),
      );
      canvas.restore();
    }

    // Glowing swipe blade trail
    for (int i = 1; i < engine.trail.length; i++) {
      final a = engine.trail[i - 1];
      final b = engine.trail[i];
      if ((b.pos - a.pos).distance > 90) continue;
      final alpha = (b.life / 0.18).clamp(0.0, 1.0);
      canvas.drawLine(
        a.pos,
        b.pos,
        Paint()
          ..color = ArcadeColors.cyan.withValues(alpha: alpha * 0.9)
          ..strokeWidth = 5 * alpha + 1.2
          ..strokeCap = StrokeCap.round,
      );
    }

    _paintParticlesAndPopups(canvas, engine.particles, engine.popups);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SlicePainter oldDelegate) => true;
}

class FruitSliceScreen extends StatefulWidget {
  const FruitSliceScreen({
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
  State<FruitSliceScreen> createState() => _FruitSliceScreenState();
}

class _FruitSliceScreenState extends State<FruitSliceScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _SliceEngine _engine = _SliceEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.fruitSlice);
    _match = _TurnMatchState(
      gameId: GameId.fruitSlice,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount:
          (cfg?.vsBot ?? false) ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.fruitSlice);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    _playSliceFeedback(res.slicedFruit, res.hitBomb, res.combo);
    if (res.over) {
      _finishTurn();
    } else {
      setState(() {});
    }
  }

  void _playSliceFeedback(bool slicedFruit, bool hitBomb, bool combo) {
    if (hitBomb) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    } else if (combo) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else if (slicedFruit) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 2000 && !_engine.roundEnded; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
    final score = _engine.score;
    _match.scores[_match.activePlayer] = score;
    _match.moveCount++;
    _match.lastTurnScore = score;
    _match.lastTurnReason = '25s blitz complete — $score pts sliced!';

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.fruitSlice,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot, int? nextPlayerCount}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() {
      _match.reset(nextVsBot: nextVsBot, nextPlayerCount: nextPlayerCount);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.fruitSlice);
    final activeColor = ArcadeColors.playerColor(
        _match.activePlayer % ArcadeColors.playerColors.length);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: _match.playerCount,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) slicing plasma orbs...'
              : 'Swipe across plasma orbs for combos — avoid red bombs!',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      onChangePlayerCount: (c) => _restart(nextPlayerCount: c),
      board: _ArcadeCanvasViewport(
        aspectRatio: _SliceEngine.worldW / _SliceEngine.worldH,
        match: _match,
        accentColor: activeColor,
        painter: _SlicePainter(engine: _engine),
        readySubtitle:
            '25s blitz! Swipe through multiple glowing orbs in one motion for combos.',
        actionLabel: 'START 25S BLITZ',
        onStartTurn: _startOrAdvance,
        onFastFinishBot: _fastFinishBot,
        onPanStart: (pos, sz) => _engine.startSwipe(
          Offset(
            (pos.dx / sz.width) * _SliceEngine.worldW,
            (pos.dy / sz.height) * _SliceEngine.worldH,
          ),
        ),
        onPanUpdate: (pos, sz) {
          final res = _engine.moveSwipe(
            Offset(
              (pos.dx / sz.width) * _SliceEngine.worldW,
              (pos.dy / sz.height) * _SliceEngine.worldH,
            ),
          );
          _playSliceFeedback(res.slicedFruit, res.hitBomb, res.combo);
        },
        onPanEnd: _engine.endSwipe,
        topBadges: <Widget>[
          _CanvasHudPill(
            label: 'SCORE ${_engine.score}',
            color: activeColor,
            icon: Icons.bolt_rounded,
          ),
          _CanvasHudPill(
            label: '${_engine.timeRemaining.ceil()}S',
            color: _engine.timeRemaining <= 5
                ? ArcadeColors.coral
                : ArcadeColors.amber,
            icon: Icons.timer_rounded,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 7. PAC-MAZE (Neon Pac-Maze — GameId.pacMaze)
// ============================================================================

enum _PacDir {
  none(0, 0),
  up(0, -1),
  down(0, 1),
  left(-1, 0),
  right(1, 0);

  const _PacDir(this.dx, this.dy);
  final int dx;
  final int dy;

  _PacDir get opposite {
    switch (this) {
      case _PacDir.up:
        return _PacDir.down;
      case _PacDir.down:
        return _PacDir.up;
      case _PacDir.left:
        return _PacDir.right;
      case _PacDir.right:
        return _PacDir.left;
      case _PacDir.none:
        return _PacDir.none;
    }
  }
}

enum _GhostState { scatter, chase, frightened }

class _MazeGhost {
  _MazeGhost({
    required this.id,
    required this.x,
    required this.y,
    required this.color,
    required this.scatterTarget,
  });

  final int id;
  double x;
  double y;
  final Color color;
  final Point<int> scatterTarget;
  _PacDir dir = _PacDir.up;
  double respawnTimer = 0;

  int get gx => x.round().clamp(0, 12);
  int get gy => y.round().clamp(0, 12);
}

class Point<T extends num> {
  const Point(this.x, this.y);
  final T x;
  final T y;
}

class _PacMazeEngine {
  static const int size = 13;
  static const double roundTimeCap = 55.0;

  static const List<String> _layout = <String>[
    '#############',
    '#O.........O#',
    '#.##.###.##.#',
    '#...........#',
    '#.##.#.#.##.#',
    '#...........#',
    '....#GGG#....',
    '#...#####...#',
    '#...........#',
    '#.##.#.#.##.#',
    '#.....P.....#',
    '#O.#..#..#.O#',
    '#############',
  ];

  final math.Random _rng = math.Random();
  late List<List<int>> pellets; // 0 empty, 1 pellet, 2 power orb
  double pacX = 6;
  double pacY = 10;
  _PacDir pacDir = _PacDir.left;
  _PacDir queuedDir = _PacDir.left;
  int lives = 2;
  int score = 0;
  int pelletsLeft = 0;
  int ghostCombo = 0;
  double frightenedTimer = 0;
  double modeTimer = 0;
  double timeLeft = roundTimeCap;
  double animTime = 0;
  double invulnTimer = 0;
  bool turnOver = false;
  String endReason = '';

  final List<_MazeGhost> ghosts = <_MazeGhost>[];
  final List<_FloatingPopup> popups = <_FloatingPopup>[];

  void reset() {
    pellets = List<List<int>>.generate(size, (y) {
      return List<int>.generate(size, (x) {
        final ch = _layout[y][x];
        if (ch == '.') return 1;
        if (ch == 'O') return 2;
        return 0;
      });
    });
    pelletsLeft = 0;
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        if (pellets[y][x] > 0) pelletsLeft++;
      }
    }
    lives = 2;
    score = 0;
    ghostCombo = 0;
    frightenedTimer = 0;
    modeTimer = 0;
    timeLeft = roundTimeCap;
    animTime = 0;
    invulnTimer = 0;
    turnOver = false;
    endReason = '';
    popups.clear();
    _resetPositions();
  }

  void _resetPositions() {
    pacX = 6;
    pacY = 10;
    pacDir = _PacDir.left;
    queuedDir = _PacDir.left;
    ghosts
      ..clear()
      ..addAll(<_MazeGhost>[
        _MazeGhost(
          id: 0,
          x: 6,
          y: 6,
          color: ArcadeColors.coral,
          scatterTarget: const Point<int>(11, 1),
        ),
        _MazeGhost(
          id: 1,
          x: 5,
          y: 6,
          color: ArcadeColors.violet,
          scatterTarget: const Point<int>(1, 1),
        ),
        _MazeGhost(
          id: 2,
          x: 7,
          y: 6,
          color: ArcadeColors.cyan,
          scatterTarget: const Point<int>(11, 11),
        ),
      ]);
  }

  bool isWall(int x, int y, {bool allowGhostHouse = false}) {
    if (y < 0 || y >= size) return true;
    if (x < 0 || x >= size) {
      return y != 6; // Tunnel wrap on row 6
    }
    final ch = _layout[y][x];
    if (ch == '#') return true;
    if (!allowGhostHouse && ch == 'G') return true;
    return false;
  }

  int _wrapX(int x) => (x + size) % size;

  _GhostState get globalGhostMode {
    if (frightenedTimer > 0) return _GhostState.frightened;
    final cycle = modeTimer % 14.0;
    return cycle < 4.0 ? _GhostState.scatter : _GhostState.chase;
  }

  void setInputDir(_PacDir dir) {
    if (dir != _PacDir.none) queuedDir = dir;
  }

  ({bool pellet, bool power, bool eatGhost, bool hurt, bool clear}) step(
    double dt, {
    bool isBot = false,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    bool atePellet = false;
    bool atePower = false;
    bool ateGhost = false;
    bool hurt = false;
    bool cleared = false;

    if (turnOver) {
      for (final p in popups) {
        p.step(dt);
      }
      popups.removeWhere((p) => !p.alive);
      return (pellet: false, power: false, eatGhost: false, hurt: false, clear: false);
    }

    animTime += dt;
    modeTimer += dt;
    timeLeft = math.max(0, timeLeft - dt);
    if (invulnTimer > 0) invulnTimer = math.max(0, invulnTimer - dt);
    if (frightenedTimer > 0) {
      frightenedTimer = math.max(0, frightenedTimer - dt);
      if (frightenedTimer <= 0) ghostCombo = 0;
    }

    if (isBot) {
      _runBot(difficulty);
    }

    // Move player along grid
    final pacMoveRes = _moveActor(
      pacX,
      pacY,
      pacDir,
      queuedDir,
      4.9 * dt,
      allowGhostHouse: false,
    );
    pacX = pacMoveRes.x;
    pacY = pacMoveRes.y;
    pacDir = pacMoveRes.dir;

    // Eat pellet at current tile
    final px = pacX.round().clamp(0, size - 1);
    final py = pacY.round().clamp(0, size - 1);
    if ((pacX - px).abs() < 0.35 && (pacY - py).abs() < 0.35) {
      final item = pellets[py][px];
      if (item == 1) {
        pellets[py][px] = 0;
        pelletsLeft--;
        score += 10;
        atePellet = true;
      } else if (item == 2) {
        pellets[py][px] = 0;
        pelletsLeft--;
        score += 50;
        frightenedTimer = 6.5;
        ghostCombo = 0;
        atePower = true;
        popups.add(
          _FloatingPopup(
            x: px.toDouble() + 0.5,
            y: py.toDouble(),
            text: 'POWER +50',
            color: ArcadeColors.amber,
          ),
        );
      }
    }

    if (pelletsLeft <= 0) {
      score += 200;
      cleared = true;
      turnOver = true;
      endReason = 'Maze cleared! +200 completion bonus!';
      return (pellet: atePellet, power: atePower, eatGhost: false, hurt: false, clear: true);
    }

    // Move ghosts
    final mode = globalGhostMode;
    final ghostSpd = mode == _GhostState.frightened ? 2.65 : 3.85;
    for (final g in ghosts) {
      if (g.respawnTimer > 0) {
        g.respawnTimer = math.max(0, g.respawnTimer - dt);
        continue;
      }
      final gx = g.x.round();
      final gy = g.y.round();
      final atCenter = (g.x - gx).abs() < 0.14 && (g.y - gy).abs() < 0.14;
      _PacDir desired = g.dir;
      if (atCenter) {
        desired = _chooseGhostDir(g, gx, gy, mode);
      }
      final moved = _moveActor(
        g.x,
        g.y,
        g.dir,
        desired,
        ghostSpd * dt,
        allowGhostHouse: _layout[gy.clamp(0, size - 1)][gx.clamp(0, size - 1)] == 'G',
      );
      g.x = moved.x;
      g.y = moved.y;
      g.dir = moved.dir;

      if (invulnTimer <= 0 &&
          hypot(g.x - pacX, g.y - pacY) < 0.62) {
        if (mode == _GhostState.frightened) {
          ghostCombo++;
          final bonus = 100 * (1 << (ghostCombo - 1).clamp(0, 2));
          score += bonus;
          ateGhost = true;
          g.x = 6;
          g.y = 6;
          g.respawnTimer = 2.0;
          popups.add(
            _FloatingPopup(
              x: pacX + 0.5,
              y: pacY,
              text: '+$bonus',
              color: ArcadeColors.cyan,
            ),
          );
        } else {
          lives--;
          hurt = true;
          if (lives <= 0) {
            turnOver = true;
            endReason = 'Caught by cyber-ghosts!';
            break;
          } else {
            invulnTimer = 1.6;
            _resetPositions();
            break;
          }
        }
      }
    }

    if (!turnOver && timeLeft <= 0) {
      turnOver = true;
      endReason = 'Time expired with $pelletsLeft dots left!';
    }

    for (final p in popups) {
      p.step(dt);
    }
    popups.removeWhere((p) => !p.alive);

    return (
      pellet: atePellet,
      power: atePower,
      eatGhost: ateGhost,
      hurt: hurt,
      clear: cleared,
    );
  }

  ({double x, double y, _PacDir dir}) _moveActor(
    double x,
    double y,
    _PacDir current,
    _PacDir wanted,
    double stepDist, {
    required bool allowGhostHouse,
  }) {
    final gx = x.round();
    final gy = y.round();
    final nearCenter = (x - gx).abs() <= stepDist + 0.08 &&
        (y - gy).abs() <= stepDist + 0.08;

    _PacDir dir = current;
    if (wanted != _PacDir.none && wanted != current) {
      final canTurn = (wanted == current.opposite) || nearCenter;
      if (canTurn) {
        final nx = _wrapX(gx + wanted.dx);
        final ny = gy + wanted.dy;
        if (!isWall(nx, ny, allowGhostHouse: allowGhostHouse)) {
          if (wanted != current.opposite) {
            x = gx.toDouble();
            y = gy.toDouble();
          }
          dir = wanted;
        }
      }
    }

    var nx = x + dir.dx * stepDist;
    var ny = y + dir.dy * stepDist;

    // Tunnel wrap
    if (ny.round() == 6) {
      if (nx < -0.49) nx += size;
      if (nx > size - 0.51) nx -= size;
    }

    final checkX = _wrapX((nx + dir.dx * 0.45).round());
    final checkY = (ny + dir.dy * 0.45).round();
    if (isWall(checkX, checkY, allowGhostHouse: allowGhostHouse)) {
      nx = gx.toDouble();
      ny = gy.toDouble();
    } else if (dir.dx != 0) {
      ny = gy.toDouble();
    } else if (dir.dy != 0) {
      nx = gx.toDouble();
    }

    return (x: nx, y: ny, dir: dir);
  }

  _PacDir _chooseGhostDir(_MazeGhost g, int gx, int gy, _GhostState mode) {
    final allowHouse = _layout[gy.clamp(0, size - 1)][gx.clamp(0, size - 1)] == 'G';
    if (allowHouse && !isWall(gx, gy - 1, allowGhostHouse: true)) {
      return _PacDir.up;
    }
    const dirs = <_PacDir>[_PacDir.up, _PacDir.left, _PacDir.down, _PacDir.right];
    final valid = <_PacDir>[];
    for (final d in dirs) {
      if (d == g.dir.opposite) continue;
      final nx = _wrapX(gx + d.dx);
      final ny = gy + d.dy;
      if (!isWall(nx, ny, allowGhostHouse: false)) valid.add(d);
    }
    if (valid.isEmpty) {
      for (final d in dirs) {
        if (!isWall(_wrapX(gx + d.dx), gy + d.dy, allowGhostHouse: allowHouse)) {
          valid.add(d);
        }
      }
    }
    if (valid.isEmpty) return _PacDir.none;

    if (mode == _GhostState.frightened) {
      // Flee from player
      _PacDir best = valid.first;
      double maxD = -1;
      for (final d in valid) {
        final nx = _wrapX(gx + d.dx);
        final ny = gy + d.dy;
        final dist = hypot(nx - pacX, ny - pacY);
        if (dist > maxD) {
          maxD = dist;
          best = d;
        }
      }
      return best;
    }

    // Target tile by ghost personality
    late Point<int> target;
    if (mode == _GhostState.scatter) {
      target = g.scatterTarget;
    } else if (g.id == 0) {
      // Blinky: direct chase
      target = Point<int>(pacX.round(), pacY.round());
    } else if (g.id == 1) {
      // Pinky: ambush 3 tiles ahead
      target = Point<int>(
        (pacX.round() + pacDir.dx * 3).clamp(1, size - 2),
        (pacY.round() + pacDir.dy * 3).clamp(1, size - 2),
      );
    } else {
      // Inky: flanker alternating between pac & center mirror
      target = (modeTimer.floor() % 6 < 3)
          ? Point<int>(pacX.round(), pacY.round())
          : g.scatterTarget;
    }

    _PacDir best = valid.first;
    double bestDist = double.infinity;
    for (final d in valid) {
      final nx = _wrapX(gx + d.dx);
      final ny = gy + d.dy;
      final dist = hypot(nx - target.x, ny - target.y);
      if (dist < bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    return best;
  }

  void _runBot(BotDifficulty difficulty) {
    final sx = pacX.round().clamp(0, size - 1);
    final sy = pacY.round().clamp(0, size - 1);
    if ((pacX - sx).abs() > 0.18 || (pacY - sy).abs() > 0.18) return;

    const dirs = <_PacDir>[_PacDir.up, _PacDir.right, _PacDir.down, _PacDir.left];
    final valid = dirs
        .where((d) => !isWall(_wrapX(sx + d.dx), sy + d.dy))
        .toList();
    if (valid.isEmpty) return;

    if (difficulty == BotDifficulty.easy) {
      // Avoid immediate ghost within 2 tiles, else prefer adjacent pellet or random
      _PacDir? safePellet;
      final safeDirs = <_PacDir>[];
      for (final d in valid) {
        final nx = _wrapX(sx + d.dx);
        final ny = sy + d.dy;
        final danger = ghosts.any((g) =>
            g.respawnTimer <= 0 &&
            globalGhostMode != _GhostState.frightened &&
            hypot(g.x - nx, g.y - ny) < 1.8);
        if (!danger) {
          safeDirs.add(d);
          if (pellets[ny][nx] > 0) safePellet = d;
        }
      }
      if (safePellet != null && _rng.nextDouble() < 0.75) {
        queuedDir = safePellet;
      } else if (safeDirs.isNotEmpty) {
        if (!safeDirs.contains(pacDir) || _rng.nextDouble() < 0.25) {
          queuedDir = safeDirs[_rng.nextInt(safeDirs.length)];
        }
      }
      return;
    }

    // BFS from each candidate step to score food vs ghost hazard
    final mode = globalGhostMode;
    _PacDir bestDir = valid.first;
    double bestScore = -1e9;

    for (final firstDir in valid) {
      final startX = _wrapX(sx + firstDir.dx);
      final startY = sy + firstDir.dy;

      // Immediate ghost penalty
      double scoreVal = 0;
      for (final g in ghosts) {
        if (g.respawnTimer > 0) continue;
        final d = hypot(g.x - startX, g.y - startY);
        if (mode == _GhostState.frightened) {
          if (d < 4.5) scoreVal += (5.0 - d) * 35;
        } else {
          final safeR = difficulty == BotDifficulty.superHard ? 3.5 : 2.3;
          if (d < safeR) scoreVal -= (safeR - d) * 140;
        }
      }

      // BFS to nearest pellet / power orb
      final distGrid = List<List<int>>.generate(
        size,
        (_) => List<int>.filled(size, -1),
      );
      distGrid[startY][startX] = 1;
      final queue = <Point<int>>[Point<int>(startX, startY)];
      int head = 0;
      int nearestPelletDist = 99;
      int nearestPowerDist = 99;

      while (head < queue.length) {
        final cur = queue[head++];
        final curD = distGrid[cur.y][cur.x];
        if (pellets[cur.y][cur.x] == 1 && curD < nearestPelletDist) {
          nearestPelletDist = curD;
        }
        if (pellets[cur.y][cur.x] == 2 && curD < nearestPowerDist) {
          nearestPowerDist = curD;
        }
        if (curD >= (difficulty == BotDifficulty.superHard ? 14 : 9)) continue;
        for (final d in dirs) {
          final nx = _wrapX(cur.x + d.dx);
          final ny = cur.y + d.dy;
          if (isWall(nx, ny) || distGrid[ny][nx] != -1) continue;
          if (difficulty == BotDifficulty.superHard &&
              mode != _GhostState.frightened &&
              ghosts.any((g) =>
                  g.respawnTimer <= 0 &&
                  hypot(g.x - nx, g.y - ny) < 1.5)) {
            continue;
          }
          distGrid[ny][nx] = curD + 1;
          queue.add(Point<int>(nx, ny));
        }
      }

      scoreVal += (30 - nearestPelletDist) * 4.0;
      if (nearestPowerDist < 99) {
        final ghostsClose = ghosts.any((g) =>
            g.respawnTimer <= 0 &&
            hypot(g.x - pacX, g.y - pacY) < 4.5);
        scoreVal += (25 - nearestPowerDist) * (ghostsClose ? 8.0 : 2.2);
      }
      if (firstDir == pacDir) scoreVal += 1.5;

      if (scoreVal > bestScore) {
        bestScore = scoreVal;
        bestDir = firstDir;
      }
    }
    queuedDir = bestDir;
  }
}

class _PacMazePainter extends CustomPainter {
  _PacMazePainter({
    required this.engine,
    required this.playerColor,
  });

  final _PacMazeEngine engine;
  final Color playerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / _PacMazeEngine.size;
    final wallPaint = Paint()..color = ArcadeColors.bgElevated;
    final wallBorder = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    for (int y = 0; y < _PacMazeEngine.size; y++) {
      for (int x = 0; x < _PacMazeEngine.size; x++) {
        final ch = _PacMazeEngine._layout[y][x];
        final rect = Rect.fromLTWH(x * cell, y * cell, cell, cell);
        if (ch == '#') {
          final r = RRect.fromRectAndRadius(
            rect.deflate(1.2),
            const Radius.circular(4),
          );
          canvas.drawRRect(r, wallPaint);
          canvas.drawRRect(r, wallBorder);
        } else if (ch == 'G') {
          canvas.drawRect(
            rect.deflate(1),
            Paint()..color = ArcadeColors.violet.withValues(alpha: 0.14),
          );
        }

        final item = engine.pellets[y][x];
        if (item == 1) {
          canvas.drawCircle(
            rect.center,
            cell * 0.11,
            Paint()..color = ArcadeColors.amber.withValues(alpha: 0.9),
          );
        } else if (item == 2) {
          final pulse = 1.0 + 0.18 * math.sin(engine.animTime * 6);
          canvas.drawCircle(
            rect.center,
            cell * 0.24 * pulse,
            Paint()..color = ArcadeColors.emerald,
          );
        }
      }
    }

    // Player Pac orb
    final blink =
        engine.invulnTimer > 0 && ((engine.invulnTimer * 14).floor().isEven);
    if (!blink) {
      final center = Offset((engine.pacX + 0.5) * cell, (engine.pacY + 0.5) * cell);
      final mouth = (0.15 + 0.25 * math.sin(engine.animTime * 16).abs());
      double baseAngle = 0;
      if (engine.pacDir == _PacDir.left) baseAngle = math.pi;
      if (engine.pacDir == _PacDir.up) baseAngle = -math.pi / 2;
      if (engine.pacDir == _PacDir.down) baseAngle = math.pi / 2;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: cell * 0.36),
        baseAngle + mouth,
        2 * math.pi - 2 * mouth,
        true,
        Paint()..color = playerColor,
      );
    }

    // Ghosts
    final isFright = engine.globalGhostMode == _GhostState.frightened;
    final flashWhite = isFright &&
        engine.frightenedTimer < 2.0 &&
        ((engine.frightenedTimer * 10).floor().isEven);
    for (final g in engine.ghosts) {
      if (g.respawnTimer > 0) continue;
      final c = Offset((g.x + 0.5) * cell, (g.y + 0.5) * cell);
      final r = cell * 0.36;
      final bodyColor = isFright
          ? (flashWhite ? ArcadeColors.textPrimary : const Color(0xFF2B6BFF))
          : g.color;

      final body = Path()
        ..addArc(
          Rect.fromCircle(center: Offset(c.dx, c.dy - r * 0.1), radius: r),
          math.pi,
          math.pi,
        )
        ..lineTo(c.dx + r, c.dy + r * 0.85)
        ..lineTo(c.dx + r * 0.35, c.dy + r * 0.5)
        ..lineTo(c.dx, c.dy + r * 0.85)
        ..lineTo(c.dx - r * 0.35, c.dy + r * 0.5)
        ..lineTo(c.dx - r, c.dy + r * 0.85)
        ..close();

      canvas.drawPath(body, Paint()..color = bodyColor.withValues(alpha: 0.92));
      // Eyes
      canvas.drawCircle(
        Offset(c.dx - r * 0.32, c.dy - r * 0.15),
        r * 0.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        Offset(c.dx + r * 0.32, c.dy - r * 0.15),
        r * 0.2,
        Paint()..color = Colors.white,
      );
    }

    // Popups scaled to cell
    for (final pop in engine.popups) {
      final tp = TextPainter(
        text: TextSpan(
          text: pop.text,
          style: TextStyle(
            color: pop.color.withValues(alpha: pop.alpha),
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(pop.x * cell - tp.width / 2, pop.y * cell - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PacMazePainter oldDelegate) => true;
}

class PacMazeScreen extends StatefulWidget {
  const PacMazeScreen({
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
  State<PacMazeScreen> createState() => _PacMazeScreenState();
}

class _PacMazeScreenState extends State<PacMazeScreen>
    with SingleTickerProviderStateMixin {
  late _TurnMatchState _match;
  final _PacMazeEngine _engine = _PacMazeEngine();
  late final AnimationController _ticker;
  Timer? _clockTimer;
  Timer? _botLaunchTimer;
  DateTime _lastTick = DateTime.now();
  Offset _pacSwipeAnchor = Offset.zero;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final diff = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.pacMaze);
    _match = _TurnMatchState(
      gameId: GameId.pacMaze,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      playerCount: 2,
      difficulty: diff,
      playerNames: cfg?.playerNames ?? widget.cache.playerNames,
    );
    _engine.reset();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onTick)
      ..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _match.phase != _TurnPhase.playing) return;
      setState(() => _match.elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.pacMaze);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botLaunchTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1e6).clamp(0.001, 0.04);
    _lastTick = now;
    if (_match.phase != _TurnPhase.playing) return;

    final res = _engine.step(
      dt,
      isBot: _match.isBotTurn,
      difficulty: _match.difficulty,
    );
    if (res.eatGhost || res.power) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    } else if (res.pellet) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
    }
    if (res.hurt) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }
    if (_engine.turnOver) {
      _finishTurn();
    } else {
      setState(() {});
    }
  }

  void _startOrAdvance() {
    _botLaunchTimer?.cancel();
    if (_match.phase == _TurnPhase.ready) {
      _engine.reset();
      _lastTick = DateTime.now();
      setState(() => _match.phase = _TurnPhase.playing);
    } else if (_match.phase == _TurnPhase.turnOver) {
      if (_match.activePlayer + 1 < _match.playerCount) {
        setState(() {
          _match.activePlayer++;
          _engine.reset();
          _match.phase = _TurnPhase.ready;
        });
        if (_match.isBotTurn) {
          _botLaunchTimer = Timer(const Duration(milliseconds: 650), () {
            if (!mounted || _match.phase != _TurnPhase.ready) return;
            _startOrAdvance();
          });
        }
      } else {
        _finalizeMatch();
      }
    }
  }

  void _fastFinishBot() {
    if (!_match.isBotTurn || _match.phase != _TurnPhase.playing) return;
    for (int i = 0; i < 4000 && !_engine.turnOver; i++) {
      _engine.step(1 / 60, isBot: true, difficulty: _match.difficulty);
    }
    _finishTurn();
  }

  void _finishTurn() {
    final score = _engine.score;
    _match.scores[_match.activePlayer] = score;
    _match.moveCount++;
    _match.lastTurnScore = score;
    _match.lastTurnReason = _engine.endReason;

    if (_match.activePlayer + 1 >= _match.playerCount) {
      _finalizeMatch();
    } else {
      setState(() => _match.phase = _TurnPhase.turnOver);
    }
  }

  Future<void> _finalizeMatch() async {
    _match.computeWinner();
    _match.phase = _TurnPhase.finished;
    _match.showVictoryOverlay = true;
    setState(() {});
    ArcadeAudioService.instance.playSfx(
      _match.vsBot && _match.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.pacMaze,
      sessionId: _match.sessionId,
      playerCount: _match.playerCount,
      vsBot: _match.vsBot,
      difficulty: _match.difficulty,
      moveCount: _match.moveCount,
      scores: List<int>.from(_match.scores),
      winnerIndex: _match.winnerIndex,
      durationSeconds: _match.elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _match.isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot}) {
    _botLaunchTimer?.cancel();
    _engine.reset();
    setState(() => _match.reset(nextVsBot: nextVsBot));
  }

  void _setDir(_PacDir dir) {
    if (_match.phase != _TurnPhase.playing || _match.isBotTurn) return;
    _engine.setInputDir(dir);
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pacMaze);
    final activeColor = ArcadeColors.playerColor(_match.activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _match.nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _match.nextDifficulty = d),
      playerNames: _match.playerNames,
      activePlayer: _match.activePlayer,
      playerCount: 2,
      scores: _match.scores,
      vsBot: _match.vsBot,
      scoreUnit: ' pts',
      statusBanner: _match.isFinished
          ? null
          : _match.isBotTurn
              ? 'Bot (${_match.difficulty.label}) navigating 13×13 neon maze...'
              : 'Swipe on maze or use D-Pad · Eat corner orbs to hunt ghosts!',
      isFinished: _match.isFinished,
      winnerIndex: _match.winnerIndex,
      victorySummary: _match.buildSummary(),
      showVictoryOverlay: _match.showVictoryOverlay,
      isNewHighScore: _match.isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = false),
      onShowVictoryOverlay: () =>
          setState(() => _match.showVictoryOverlay = true),
      elapsedSeconds: _match.elapsedSeconds,
      moveCount: _match.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_match.vsBot),
      board: Column(
        mainAxisSize: MainAxisSize.max,
        children: <Widget>[
          Expanded(
            child: Center(
              child: _ArcadeCanvasViewport(
                aspectRatio: 1.0,
                match: _match,
                accentColor: activeColor,
                painter: _PacMazePainter(engine: _engine, playerColor: activeColor),
                readySubtitle:
                    'Gobble pellets, grab corner power orbs, and outrun 3 ghost AIs!',
                actionLabel: 'ENTER MAZE',
                onStartTurn: _startOrAdvance,
                onFastFinishBot: _fastFinishBot,
                onPanStart: (pos, _) => _pacSwipeAnchor = pos,
                onPanUpdate: (pos, _) {
                  final delta = pos - _pacSwipeAnchor;
                  if (delta.distance < 16.0) return;
                  _pacSwipeAnchor = pos;
                  if (delta.dx.abs() > delta.dy.abs()) {
                    _setDir(delta.dx > 0 ? _PacDir.right : _PacDir.left);
                  } else {
                    _setDir(delta.dy > 0 ? _PacDir.down : _PacDir.up);
                  }
                },
                topBadges: <Widget>[
                  _CanvasHudPill(
                    label: 'PTS ${_engine.score} · DOTS ${_engine.pelletsLeft}',
                    color: activeColor,
                  ),
                  _CanvasHudPill(
                    label:
                        '${'♥' * _engine.lives} · ${_engine.timeLeft.ceil()}S',
                    color: _engine.frightenedTimer > 0
                        ? ArcadeColors.emerald
                        : ArcadeColors.coral,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _PacDPad(
            accentColor: activeColor,
            enabled: _match.phase == _TurnPhase.playing && !_match.isBotTurn,
            onDirection: _setDir,
          ),
        ],
      ),
    );
  }
}

class _PacDPad extends StatelessWidget {
  const _PacDPad({
    required this.accentColor,
    required this.enabled,
    required this.onDirection,
  });

  final Color accentColor;
  final bool enabled;
  final ValueChanged<_PacDir> onDirection;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, _PacDir dir) {
      return Material(
        color: ArcadeColors.bgElevated.withValues(alpha: enabled ? 0.92 : 0.45),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: enabled ? () => onDirection(dir) : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 48,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: enabled
                    ? accentColor.withValues(alpha: 0.48)
                    : ArcadeColors.borderSubtle,
              ),
            ),
            child: Icon(
              icon,
              size: 22,
              color: enabled ? accentColor : ArcadeColors.textMuted,
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        btn(Icons.keyboard_arrow_up_rounded, _PacDir.up),
        const SizedBox(height: 5),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            btn(Icons.keyboard_arrow_left_rounded, _PacDir.left),
            const SizedBox(width: 8),
            btn(Icons.keyboard_arrow_down_rounded, _PacDir.down),
            const SizedBox(width: 8),
            btn(Icons.keyboard_arrow_right_rounded, _PacDir.right),
          ],
        ),
      ],
    );
  }
}
