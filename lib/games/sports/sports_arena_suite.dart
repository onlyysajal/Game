import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

// ============================================================================
// SHARED ARENA CONFIGURATION, PARTICLES & VECTOR UTILITIES
// ============================================================================

class _ArenaConfig {
  const _ArenaConfig({
    required this.vsBot,
    required this.playerCount,
    required this.playerNames,
    required this.difficulty,
  });

  final bool vsBot;
  final int playerCount;
  final List<String> playerNames;
  final BotDifficulty difficulty;
}

_ArenaConfig _resolveArenaConfig({
  required GameMeta meta,
  required AppCacheController cache,
  CachedGameState? snapshot,
  GameLaunchConfig? launchConfig,
}) {
  final defaultCount = meta.minPlayers.clamp(2, meta.maxPlayers);
  if (launchConfig != null) {
    return _ArenaConfig(
      vsBot: meta.supportsBot && launchConfig.vsBot,
      playerCount:
          launchConfig.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames: launchConfig.playerNames,
      difficulty: launchConfig.difficulty,
    );
  }
  if (snapshot != null && !snapshot.isFinished) {
    return _ArenaConfig(
      vsBot: meta.supportsBot && snapshot.vsBot,
      playerCount: snapshot.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames:
          snapshot.playerNames.isNotEmpty ? snapshot.playerNames : cache.playerNames,
      difficulty: snapshot.difficulty,
    );
  }
  return _ArenaConfig(
    vsBot: meta.supportsBot && (snapshot?.vsBot ?? false),
    playerCount: defaultCount,
    playerNames: cache.playerNames,
    difficulty: cache.difficultyFor(meta.id),
  );
}

List<String> _buildDisplayNames({
  required int playerCount,
  required bool vsBot,
  required List<String> names,
  required BotDifficulty difficulty,
}) {
  return List<String>.generate(playerCount, (i) {
    if (vsBot && i > 0) {
      return playerCount <= 2 ? 'Bot (${difficulty.label})' : 'Bot $i';
    }
    if (i < names.length && names[i].trim().isNotEmpty) {
      return names[i].trim();
    }
    return 'Player ${i + 1}';
  });
}

double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

double _gaussianNoise(math.Random rng, double sigma) {
  final u1 = math.max(1e-6, rng.nextDouble());
  final u2 = rng.nextDouble();
  return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2) * sigma;
}

class _ArenaParticle {
  _ArenaParticle({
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
  final double radius;
  final Color color;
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

class _ArenaPopup {
  _ArenaPopup({
    required this.x,
    required this.y,
    required this.text,
    required this.color,
    this.maxLife = 0.95,
  }) : life = maxLife;

  double x;
  double y;
  final String text;
  final Color color;
  double life;
  final double maxLife;

  void step(double dt) {
    y -= 0.18 * dt;
    life -= dt;
  }

  bool get alive => life > 0;
  double get alpha => (life / maxLife).clamp(0.0, 1.0);
}

void _paintNormalizedParticles(
  Canvas canvas,
  double scale,
  List<_ArenaParticle> particles,
  List<_ArenaPopup> popups,
) {
  for (final p in particles) {
    canvas.drawCircle(
      Offset(p.x * scale, p.y * scale),
      p.radius * scale * (0.45 + 0.55 * p.alpha),
      Paint()..color = p.color.withValues(alpha: p.alpha * 0.92),
    );
  }
  for (final pop in popups) {
    final tp = TextPainter(
      text: TextSpan(
        text: pop.text,
        style: TextStyle(
          color: pop.color.withValues(alpha: pop.alpha),
          fontSize: 13.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
          shadows: <Shadow>[
            Shadow(
              color: Colors.black.withValues(alpha: pop.alpha * 0.85),
              blurRadius: 6,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(pop.x * scale - tp.width / 2, pop.y * scale - tp.height / 2),
    );
  }
}

// ============================================================================
// 1. MINI GOLF (GameId.miniGolf)
// ============================================================================

class _GolfSegment {
  const _GolfSegment(this.a, this.b);
  final Offset a;
  final Offset b;
  double get restitution => 0.86;
}

class _GolfBumper {
  const _GolfBumper({
    required this.center,
    required this.radius,
  });
  final Offset center;
  final double radius;
  double get restitution => 1.32;
}

class _GolfHole {
  const _GolfHole({
    required this.name,
    required this.par,
    required this.tee,
    required this.cup,
    required this.wallRects,
    this.segments = const <_GolfSegment>[],
    this.bumpers = const <_GolfBumper>[],
    this.waterHazards = const <Rect>[],
  });

  final String name;
  final int par;
  final Offset tee;
  final Offset cup;
  final List<Rect> wallRects;
  final List<_GolfSegment> segments;
  final List<_GolfBumper> bumpers;
  final List<Rect> waterHazards;
}

class _MiniGolfEngine {
  static const double worldW = 1.0;
  static const double worldH = 1.40;
  static const double margin = 0.055;
  static const double ballR = 0.025;
  static const double cupR = 0.041;
  static const double maxPowerSpeed = 2.05;
  static const int maxStrokesPerHole = 8;

  static const List<_GolfHole> holes = <_GolfHole>[
    _GolfHole(
      name: 'Neon Straightaway',
      par: 2,
      tee: Offset(0.50, 1.24),
      cup: Offset(0.50, 0.20),
      wallRects: <Rect>[],
      segments: < _GolfSegment>[
        _GolfSegment(Offset(0.055, 0.30), Offset(0.27, 0.055)),
        _GolfSegment(Offset(0.945, 0.30), Offset(0.73, 0.055)),
      ],
      bumpers: <_GolfBumper>[
        _GolfBumper(center: Offset(0.50, 0.72), radius: 0.058),
      ],
    ),
    _GolfHole(
      name: 'Split Channel',
      par: 3,
      tee: Offset(0.50, 1.24),
      cup: Offset(0.50, 0.18),
      wallRects: <Rect>[
        Rect.fromLTWH(0.055, 0.75, 0.28, 0.055),
        Rect.fromLTWH(0.665, 0.75, 0.28, 0.055),
        Rect.fromLTWH(0.41, 0.43, 0.18, 0.065),
      ],
      waterHazards: <Rect>[
        Rect.fromLTWH(0.07, 0.38, 0.17, 0.23),
      ],
      bumpers: <_GolfBumper>[
        _GolfBumper(center: Offset(0.80, 0.47), radius: 0.045),
      ],
    ),
    _GolfHole(
      name: 'Pinball Alley',
      par: 3,
      tee: Offset(0.24, 1.24),
      cup: Offset(0.76, 0.19),
      wallRects: <Rect>[
        Rect.fromLTWH(0.54, 0.96, 0.405, 0.05),
      ],
      segments: <_GolfSegment>[
        _GolfSegment(Offset(0.055, 0.32), Offset(0.30, 0.055)),
      ],
      bumpers: <_GolfBumper>[
        _GolfBumper(center: Offset(0.36, 0.88), radius: 0.050),
        _GolfBumper(center: Offset(0.66, 0.70), radius: 0.052),
        _GolfBumper(center: Offset(0.36, 0.52), radius: 0.050),
        _GolfBumper(center: Offset(0.62, 0.35), radius: 0.046),
      ],
    ),
    _GolfHole(
      name: 'Lagoon Dogleg',
      par: 3,
      tee: Offset(0.22, 1.24),
      cup: Offset(0.78, 0.22),
      wallRects: <Rect>[
        Rect.fromLTWH(0.42, 0.50, 0.06, 0.46),
      ],
      segments: <_GolfSegment>[
        _GolfSegment(Offset(0.055, 0.34), Offset(0.34, 0.055)),
        _GolfSegment(Offset(0.945, 0.32), Offset(0.76, 0.055)),
      ],
      waterHazards: <Rect>[
        Rect.fromLTWH(0.48, 0.55, 0.46, 0.39),
      ],
    ),
    _GolfHole(
      name: 'Double Dogleg',
      par: 4,
      tee: Offset(0.80, 1.24),
      cup: Offset(0.22, 0.19),
      wallRects: <Rect>[
        Rect.fromLTWH(0.32, 0.94, 0.625, 0.05),
        Rect.fromLTWH(0.055, 0.63, 0.625, 0.05),
        Rect.fromLTWH(0.34, 0.34, 0.605, 0.05),
      ],
      bumpers: <_GolfBumper>[
        _GolfBumper(center: Offset(0.20, 0.48), radius: 0.044),
        _GolfBumper(center: Offset(0.78, 0.78), radius: 0.044),
      ],
    ),
    _GolfHole(
      name: 'Citadel Finale',
      par: 4,
      tee: Offset(0.50, 1.26),
      cup: Offset(0.50, 0.22),
      wallRects: <Rect>[
        Rect.fromLTWH(0.27, 0.13, 0.055, 0.25),
        Rect.fromLTWH(0.675, 0.13, 0.055, 0.25),
        Rect.fromLTWH(0.27, 0.13, 0.46, 0.045),
      ],
      segments: <_GolfSegment>[
        _GolfSegment(Offset(0.055, 0.26), Offset(0.22, 0.055)),
        _GolfSegment(Offset(0.945, 0.26), Offset(0.78, 0.055)),
      ],
      waterHazards: <Rect>[
        Rect.fromLTWH(0.06, 0.72, 0.26, 0.22),
        Rect.fromLTWH(0.68, 0.72, 0.26, 0.22),
      ],
      bumpers: <_GolfBumper>[
        _GolfBumper(center: Offset(0.39, 0.52), radius: 0.046),
        _GolfBumper(center: Offset(0.61, 0.52), radius: 0.046),
      ],
    ),
  ];

  static ({
    Offset pos,
    Offset vel,
    bool hitWall,
    int? hitBumperIndex,
    bool inWater,
    bool inCup,
  }) stepBall({
    required _GolfHole hole,
    required Offset pos,
    required Offset vel,
    required double dt,
  }) {
    var x = pos.dx;
    var y = pos.dy;
    var vx = vel.dx;
    var vy = vel.dy;
    var hitWall = false;
    int? hitBumperIndex;
    var inWater = false;
    var inCup = false;

    const subSteps = 6;
    final sdt = dt / subSteps;

    for (int s = 0; s < subSteps; s++) {
      x += vx * sdt;
      y += vy * sdt;

      // Outer course boundaries
      const left = margin + ballR;
      const right = worldW - margin - ballR;
      const top = margin + ballR;
      const bottom = worldH - margin - ballR;

      if (x < left) {
        x = left;
        if (vx < 0) {
          vx = -vx * 0.84;
          hitWall = true;
        }
      } else if (x > right) {
        x = right;
        if (vx > 0) {
          vx = -vx * 0.84;
          hitWall = true;
        }
      }
      if (y < top) {
        y = top;
        if (vy < 0) {
          vy = -vy * 0.84;
          hitWall = true;
        }
      } else if (y > bottom) {
        y = bottom;
        if (vy > 0) {
          vy = -vy * 0.84;
          hitWall = true;
        }
      }

      // Wall rectangles
      for (final rect in hole.wallRects) {
        final cx = x.clamp(rect.left, rect.right);
        final cy = y.clamp(rect.top, rect.bottom);
        final dx = x - cx;
        final dy = y - cy;
        final distSq = dx * dx + dy * dy;
        if (distSq < ballR * ballR) {
          final dist = math.sqrt(distSq);
          double nx;
          double ny;
          if (dist > 1e-6) {
            nx = dx / dist;
            ny = dy / dist;
            x = cx + nx * ballR;
            y = cy + ny * ballR;
          } else {
            // Inside rect fallback: push out nearest edge
            final dLeft = (x - rect.left).abs();
            final dRight = (rect.right - x).abs();
            final dTop = (y - rect.top).abs();
            final dBottom = (rect.bottom - y).abs();
            final m = math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));
            if (m == dLeft) {
              nx = -1;
              ny = 0;
              x = rect.left - ballR;
            } else if (m == dRight) {
              nx = 1;
              ny = 0;
              x = rect.right + ballR;
            } else if (m == dTop) {
              nx = 0;
              ny = -1;
              y = rect.top - ballR;
            } else {
              nx = 0;
              ny = 1;
              y = rect.bottom + ballR;
            }
          }
          final dot = vx * nx + vy * ny;
          if (dot < 0) {
            vx -= 1.84 * dot * nx;
            vy -= 1.84 * dot * ny;
            hitWall = true;
          }
        }
      }

      // Diagonal wall segments
      for (final seg in hole.segments) {
        final abx = seg.b.dx - seg.a.dx;
        final aby = seg.b.dy - seg.a.dy;
        final abLenSq = abx * abx + aby * aby;
        if (abLenSq <= 1e-8) continue;
        final t = (((x - seg.a.dx) * abx + (y - seg.a.dy) * aby) / abLenSq)
            .clamp(0.0, 1.0);
        final cx = seg.a.dx + abx * t;
        final cy = seg.a.dy + aby * t;
        final dx = x - cx;
        final dy = y - cy;
        final distSq = dx * dx + dy * dy;
        const minR = ballR + 0.008;
        if (distSq < minR * minR && distSq > 1e-10) {
          final dist = math.sqrt(distSq);
          final nx = dx / dist;
          final ny = dy / dist;
          x = cx + nx * minR;
          y = cy + ny * minR;
          final dot = vx * nx + vy * ny;
          if (dot < 0) {
            vx -= (1 + seg.restitution) * dot * nx;
            vy -= (1 + seg.restitution) * dot * ny;
            hitWall = true;
          }
        }
      }

      // Circular neon bumpers
      for (int i = 0; i < hole.bumpers.length; i++) {
        final b = hole.bumpers[i];
        final dx = x - b.center.dx;
        final dy = y - b.center.dy;
        final minR = ballR + b.radius;
        final distSq = dx * dx + dy * dy;
        if (distSq < minR * minR && distSq > 1e-10) {
          final dist = math.sqrt(distSq);
          final nx = dx / dist;
          final ny = dy / dist;
          x = b.center.dx + nx * minR;
          y = b.center.dy + ny * minR;
          final dot = vx * nx + vy * ny;
          if (dot < 0) {
            vx -= (1 + b.restitution) * dot * nx;
            vy -= (1 + b.restitution) * dot * ny;
            // Ensure snappy bumper kick
            final spd = _hypot(vx, vy);
            if (spd < 0.65) {
              vx = nx * 0.72;
              vy = ny * 0.72;
            }
            hitBumperIndex = i;
          }
        }
      }

      // Water hazard check
      for (final water in hole.waterHazards) {
        if (water.contains(Offset(x, y))) {
          inWater = true;
          break;
        }
      }
      if (inWater) break;

      // Cup capture physics
      final cdx = hole.cup.dx - x;
      final cdy = hole.cup.dy - y;
      final cDist = _hypot(cdx, cdy);
      if (cDist < cupR) {
        final spd = _hypot(vx, vy);
        if (cDist < cupR * 0.78 && spd < 1.15) {
          inCup = true;
          x = hole.cup.dx;
          y = hole.cup.dy;
          vx = 0;
          vy = 0;
          break;
        } else {
          // Cup lip gravity pull
          final pull = 1.6 * sdt;
          if (cDist > 1e-4) {
            vx += (cdx / cDist) * pull;
            vy += (cdy / cDist) * pull;
          }
        }
      }

      // Surface turf friction
      final damp = math.exp(-1.55 * sdt);
      vx *= damp;
      vy *= damp;
    }

    if (_hypot(vx, vy) < 0.028) {
      vx = 0;
      vy = 0;
    }

    return (
      pos: Offset(x, y),
      vel: Offset(vx, vy),
      hitWall: hitWall,
      hitBumperIndex: hitBumperIndex,
      inWater: inWater,
      inCup: inCup,
    );
  }

  /// Generates dotted trajectory preview points (with up to 1 wall bounce).
  static List<Offset> predictTrajectory({
    required _GolfHole hole,
    required Offset startPos,
    required Offset initialVel,
  }) {
    final pts = <Offset>[];
    var p = startPos;
    var v = initialVel;
    var bounces = 0;
    const dt = 0.016;
    for (int i = 0; i < 24; i++) {
      final res = stepBall(hole: hole, pos: p, vel: v, dt: dt);
      p = res.pos;
      v = res.vel;
      if (res.hitWall || res.hitBumperIndex != null) bounces++;
      if (i % 2 == 0) pts.add(p);
      if (bounces > 1 || res.inCup || res.inWater || v == Offset.zero) break;
    }
    return pts;
  }

  /// Bot AI choosing angle and power via physics rollout simulation.
  static Offset chooseBotShot({
    required math.Random rng,
    required BotDifficulty difficulty,
    required _GolfHole hole,
    required Offset ballPos,
  }) {
    final toCup = hole.cup - ballPos;
    final directAngle = math.atan2(toCup.dy, toCup.dx);
    final dist = toCup.distance;

    if (difficulty == BotDifficulty.easy) {
      final angle = directAngle + _gaussianNoise(rng, 0.25);
      final spd = (0.65 + dist * 1.15 + _gaussianNoise(rng, 0.28))
          .clamp(0.45, maxPowerSpeed * 0.92);
      return Offset(math.cos(angle) * spd, math.sin(angle) * spd);
    }

    final angleSamples = difficulty == BotDifficulty.superHard ? 44 : 24;
    final powerSteps = difficulty == BotDifficulty.superHard
        ? <double>[0.45, 0.66, 0.84, 1.0]
        : <double>[0.52, 0.76, 0.96];

    var bestVel = Offset(
      math.cos(directAngle) * 1.1,
      math.sin(directAngle) * 1.1,
    );
    var bestCost = double.infinity;

    for (int ai = 0; ai < angleSamples; ai++) {
      // Sweep full 360 around ball plus denser focus toward cup
      final angle = ai < angleSamples ~/ 2
          ? directAngle +
              ((ai - angleSamples ~/ 4) / (angleSamples ~/ 4)) * (math.pi * 0.45)
          : (ai / angleSamples) * math.pi * 2;
      for (final pFactor in powerSteps) {
        final spd = maxPowerSpeed * pFactor;
        var simPos = ballPos;
        var simVel = Offset(math.cos(angle) * spd, math.sin(angle) * spd);
        var penalty = 0.0;
        var holed = false;

        for (int step = 0; step < 95; step++) {
          final res = stepBall(
            hole: hole,
            pos: simPos,
            vel: simVel,
            dt: 0.025,
          );
          simPos = res.pos;
          simVel = res.vel;
          if (res.inWater) {
            penalty += 4.5;
            break;
          }
          if (res.inCup) {
            holed = true;
            break;
          }
          if (simVel == Offset.zero) break;
        }

        final endDist = holed ? -2.0 : (simPos - hole.cup).distance;
        final cost = endDist + penalty + pFactor * 0.05;
        if (cost < bestCost) {
          bestCost = cost;
          bestVel = Offset(math.cos(angle) * spd, math.sin(angle) * spd);
        }
      }
    }

    final angleSigma = difficulty == BotDifficulty.superHard ? 0.014 : 0.065;
    final spdSigma = difficulty == BotDifficulty.superHard ? 0.035 : 0.13;
    final baseAng = math.atan2(bestVel.dy, bestVel.dx);
    final baseSpd = bestVel.distance;
    final finalAng = baseAng + _gaussianNoise(rng, angleSigma);
    final finalSpd =
        (baseSpd + _gaussianNoise(rng, spdSigma)).clamp(0.32, maxPowerSpeed);
    return Offset(math.cos(finalAng) * finalSpd, math.sin(finalAng) * finalSpd);
  }
}

class MiniGolfScreen extends StatefulWidget {
  const MiniGolfScreen({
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
  State<MiniGolfScreen> createState() => _MiniGolfScreenState();
}

class _MiniGolfScreenState extends State<MiniGolfScreen>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  Duration? _lastTick;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _holeAdvanceTimer;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  int _holeIndex = 0;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _statusText = 'Drag back from ball to putt';

  late List<int> _totalStrokes;
  late List<int> _holeStrokes;
  late List<Offset> _ballPositions;
  late List<Offset> _lastSafePositions;
  late List<bool> _holedPlayers;

  Offset _activeVel = Offset.zero;
  bool _isRolling = false;
  bool _isDragging = false;
  Offset _dragAnchor = Offset.zero;
  Offset _dragCurrent = Offset.zero;
  final List<Offset> _ballTrail = <Offset>[];
  final List<_ArenaParticle> _particles = <_ArenaParticle>[];
  final List<_ArenaPopup> _popups = <_ArenaPopup>[];
  final Map<int, double> _bumperFlash = <int, double>{};

  late String _sessionId;

  _GolfHole get _hole => _MiniGolfEngine.holes[_holeIndex];
  bool get _isBotTurn => _vsBot && _activePlayer == 1;

  @override
  void initState() {
    super.initState();
    _initFromConfig();
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.miniGolf);
  }

  void _initFromConfig() {
    final cfg = _resolveArenaConfig(
      meta: GameCatalog.byId(GameId.miniGolf),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatch();
  }

  void _resetMatch() {
    _botTimer?.cancel();
    _holeAdvanceTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'mini_golf_${DateTime.now().millisecondsSinceEpoch}';
    _holeIndex = 0;
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _totalStrokes = List<int>.filled(_playerCount, 0);
    _setupHole(0);
  }

  void _setupHole(int index) {
    _holeIndex = index;
    final tee = _MiniGolfEngine.holes[index].tee;
    _holeStrokes = List<int>.filled(_playerCount, 0);
    _ballPositions = List<Offset>.filled(_playerCount, tee);
    _lastSafePositions = List<Offset>.filled(_playerCount, tee);
    _holedPlayers = List<bool>.filled(_playerCount, false);
    _activePlayer = 0;
    _activeVel = Offset.zero;
    _isRolling = false;
    _isDragging = false;
    _ballTrail.clear();
    _particles.clear();
    _popups.clear();
    _bumperFlash.clear();
    _statusText =
        'Hole ${_holeIndex + 1}/6 · ${_hole.name} (Par ${_hole.par})';
    _scheduleBotIfNeeded();
  }

  void _scheduleBotIfNeeded() {
    _botTimer?.cancel();
    if (_isFinished || !_isBotTurn || _isRolling || _holedPlayers[_activePlayer]) {
      return;
    }
    _botTimer = Timer(const Duration(milliseconds: 620), () {
      if (!mounted || _isFinished || !_isBotTurn || _isRolling) return;
      final vel = _MiniGolfEngine.chooseBotShot(
        rng: _rng,
        difficulty: _difficulty,
        hole: _hole,
        ballPos: _ballPositions[_activePlayer],
      );
      _launchPutt(vel);
    });
  }

  void _launchPutt(Offset velocity) {
    _lastSafePositions[_activePlayer] = _ballPositions[_activePlayer];
    _activeVel = velocity;
    _isRolling = true;
    _isDragging = false;
    _ballTrail.clear();
    _totalStrokes[_activePlayer]++;
    _holeStrokes[_activePlayer]++;
    _moveCount++;
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    setState(() {
      _statusText =
          'Stroke ${_holeStrokes[_activePlayer]} · ${_hole.name} (Par ${_hole.par})';
    });
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.033);
    if (dt <= 0) return;

    var dirty = false;

    for (final p in _particles) {
      p.step(dt);
      dirty = true;
    }
    _particles.removeWhere((p) => !p.alive);

    for (final pop in _popups) {
      pop.step(dt);
      dirty = true;
    }
    _popups.removeWhere((p) => !p.alive);

    if (_bumperFlash.isNotEmpty) {
      final keys = _bumperFlash.keys.toList();
      for (final k in keys) {
        final next = _bumperFlash[k]! - dt * 3.5;
        if (next <= 0) {
          _bumperFlash.remove(k);
        } else {
          _bumperFlash[k] = next;
        }
      }
      dirty = true;
    }

    if (_isRolling && !_isFinished) {
      final res = _MiniGolfEngine.stepBall(
        hole: _hole,
        pos: _ballPositions[_activePlayer],
        vel: _activeVel,
        dt: dt,
      );
      _ballPositions[_activePlayer] = res.pos;
      _activeVel = res.vel;
      _ballTrail.add(res.pos);
      if (_ballTrail.length > 14) _ballTrail.removeAt(0);
      dirty = true;

      if (res.hitWall) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      }
      if (res.hitBumperIndex != null) {
        _bumperFlash[res.hitBumperIndex!] = 1.0;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        _spawnBurst(res.pos, ArcadeColors.amber, 8);
      }

      if (res.inWater) {
        _isRolling = false;
        _activeVel = Offset.zero;
        _totalStrokes[_activePlayer]++;
        _holeStrokes[_activePlayer]++;
        _spawnBurst(res.pos, ArcadeColors.cyan, 16);
        _popups.add(_ArenaPopup(
          x: res.pos.dx,
          y: res.pos.dy,
          text: 'WATER +1',
          color: ArcadeColors.coral,
        ));
        _ballPositions[_activePlayer] = _lastSafePositions[_activePlayer];
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
        _onStrokeSettled(holed: false);
      } else if (res.inCup) {
        _isRolling = false;
        _activeVel = Offset.zero;
        _holedPlayers[_activePlayer] = true;
        final s = _holeStrokes[_activePlayer];
        final diff = s - _hole.par;
        final call = s == 1
            ? 'HOLE IN ONE!'
            : diff <= -1
                ? 'BIRDIE!'
                : diff == 0
                    ? 'PAR!'
                    : '+$diff';
        _spawnBurst(_hole.cup, ArcadeColors.emerald, 22);
        _popups.add(_ArenaPopup(
          x: _hole.cup.dx,
          y: _hole.cup.dy - 0.04,
          text: call,
          color: ArcadeColors.emerald,
        ));
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
        _onStrokeSettled(holed: true);
      } else if (_activeVel == Offset.zero) {
        _isRolling = false;
        _onStrokeSettled(holed: false);
      }
    }

    if (dirty && mounted) setState(() {});
  }

  void _spawnBurst(Offset pos, Color color, int count) {
    for (int i = 0; i < count; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.18 + _rng.nextDouble() * 0.42;
      _particles.add(_ArenaParticle(
        x: pos.dx,
        y: pos.dy,
        vx: math.cos(a) * spd,
        vy: math.sin(a) * spd,
        radius: 0.008 + _rng.nextDouble() * 0.008,
        color: color,
        maxLife: 0.45 + _rng.nextDouble() * 0.25,
      ));
    }
  }

  void _onStrokeSettled({required bool holed}) {
    if (!holed &&
        _holeStrokes[_activePlayer] >= _MiniGolfEngine.maxStrokesPerHole) {
      _holedPlayers[_activePlayer] = true;
      _popups.add(_ArenaPopup(
        x: _ballPositions[_activePlayer].dx,
        y: _ballPositions[_activePlayer].dy - 0.04,
        text: 'MAX STROKES (8)',
        color: ArcadeColors.amber,
      ));
    }

    if (_holedPlayers.every((e) => e)) {
      if (_holeIndex + 1 < _MiniGolfEngine.holes.length) {
        _statusText = 'Hole ${_holeIndex + 1} complete! Advancing...';
        _holeAdvanceTimer?.cancel();
        _holeAdvanceTimer = Timer(const Duration(milliseconds: 950), () {
          if (!mounted || _isFinished) return;
          setState(() => _setupHole(_holeIndex + 1));
        });
      } else {
        _finishMatch();
      }
      return;
    }

    // Advance to next player not yet holed out
    for (int step = 1; step <= _playerCount; step++) {
      final next = (_activePlayer + step) % _playerCount;
      if (!_holedPlayers[next]) {
        _activePlayer = next;
        break;
      }
    }
    _statusText =
        'Hole ${_holeIndex + 1}/6 · ${_hole.name} (Par ${_hole.par})';
    _scheduleBotIfNeeded();
  }

  Future<void> _finishMatch() async {
    _isFinished = true;
    int best = _totalStrokes[0];
    int bestIdx = 0;
    int ties = 1;
    for (int i = 1; i < _playerCount; i++) {
      if (_totalStrokes[i] < best) {
        best = _totalStrokes[i];
        bestIdx = i;
        ties = 1;
      } else if (_totalStrokes[i] == best) {
        ties++;
      }
    }
    _winnerIndex = ties > 1 ? null : bestIdx;
    final names = _buildDisplayNames(
      playerCount: _playerCount,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    _victorySummary = _winnerIndex == null
        ? 'Tied on the 6th green at $best total strokes!'
        : '${names[_winnerIndex!]} wins with $best total strokes!';
    _showVictoryOverlay = true;

    ArcadeAudioService.instance.playSfx(
      _winnerIndex == 0 || !_vsBot ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.miniGolf,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_totalStrokes),
      winnerIndex: _winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  Offset _pullVelocity(Offset anchor, Offset current) {
    final pull = anchor - current;
    final dist = pull.distance;
    if (dist < 0.025) return Offset.zero;
    const maxPull = 0.28;
    final ratio = (dist / maxPull).clamp(0.0, 1.0);
    final spd = ratio * _MiniGolfEngine.maxPowerSpeed;
    return Offset(pull.dx / dist * spd, pull.dy / dist * spd);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _holeAdvanceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.miniGolf);
    final names = _buildDisplayNames(
      playerCount: _playerCount,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final canInteract = !_isFinished && !_isRolling && !_isBotTurn &&
        !_holedPlayers[_activePlayer];

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _totalStrokes,
      playerNames: names,
      scoreUnit: 'str',
      vsBot: _vsBot,
      difficulty: _difficulty,
      statusBanner: _statusText,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(_resetMatch),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        if (_vsBot) _playerCount = 2;
        _resetMatch();
      }),
      onChangePlayerCount: (count) => setState(() {
        _playerCount = count;
        _resetMatch();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      extraControl: ArcadeIconPill(
        icon: Icons.flag_rounded,
        onTap: null,
        badgeText: 'H${_holeIndex + 1}/6 · P${_hole.par}',
        color: ArcadeColors.emerald,
      ),
      board: Center(
        child: AspectRatio(
          aspectRatio: _MiniGolfEngine.worldW / _MiniGolfEngine.worldH,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = constraints.maxWidth / _MiniGolfEngine.worldW;
              final ball = _ballPositions[_activePlayer];
              final dragVel = _isDragging
                  ? _pullVelocity(_dragAnchor, _dragCurrent)
                  : Offset.zero;
              final preview = _isDragging && dragVel != Offset.zero
                  ? _MiniGolfEngine.predictTrajectory(
                      hole: _hole,
                      startPos: ball,
                      initialVel: dragVel,
                    )
                  : const <Offset>[];

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: canInteract
                    ? (d) {
                        final p = Offset(
                          d.localPosition.dx / scale,
                          d.localPosition.dy / scale,
                        );
                        setState(() {
                          _isDragging = true;
                          _dragAnchor =
                              (p - ball).distance < 0.16 ? ball : p;
                          _dragCurrent = p;
                        });
                      }
                    : null,
                onPanUpdate: _isDragging
                    ? (d) {
                        final p = Offset(
                          d.localPosition.dx / scale,
                          d.localPosition.dy / scale,
                        );
                        setState(() => _dragCurrent = p);
                      }
                    : null,
                onPanEnd: _isDragging
                    ? (_) {
                        final v = _pullVelocity(_dragAnchor, _dragCurrent);
                        setState(() => _isDragging = false);
                        if (v.distance > 0.16) {
                          _launchPutt(v);
                        }
                      }
                    : null,
                onPanCancel: _isDragging
                    ? () => setState(() => _isDragging = false)
                    : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.45),
                      width: 1.8,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.15),
                        blurRadius: 22,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _MiniGolfPainter(
                        hole: _hole,
                        ballPositions: _ballPositions,
                        holedPlayers: _holedPlayers,
                        activePlayer: _activePlayer,
                        isDragging: _isDragging,
                        dragVel: dragVel,
                        previewPoints: preview,
                        ballTrail: _ballTrail,
                        particles: _particles,
                        popups: _popups,
                        bumperFlash: _bumperFlash,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MiniGolfPainter extends CustomPainter {
  _MiniGolfPainter({
    required this.hole,
    required this.ballPositions,
    required this.holedPlayers,
    required this.activePlayer,
    required this.isDragging,
    required this.dragVel,
    required this.previewPoints,
    required this.ballTrail,
    required this.particles,
    required this.popups,
    required this.bumperFlash,
  });

  final _GolfHole hole;
  final List<Offset> ballPositions;
  final List<bool> holedPlayers;
  final int activePlayer;
  final bool isDragging;
  final Offset dragVel;
  final List<Offset> previewPoints;
  final List<Offset> ballTrail;
  final List<_ArenaParticle> particles;
  final List<_ArenaPopup> popups;
  final Map<int, double> bumperFlash;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _MiniGolfEngine.worldW;
    final m = _MiniGolfEngine.margin * s;
    final courseRect = Rect.fromLTRB(
      m,
      m,
      size.width - m,
      size.height - m,
    );

    // Outer frame
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0A101E),
    );

    // Turf surface with subtle mowed stripes
    canvas.drawRRect(
      RRect.fromRectAndRadius(courseRect, const Radius.circular(14)),
      Paint()..color = const Color(0xFF0F2924),
    );
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(courseRect, const Radius.circular(14)),
    );
    const stripeCount = 14;
    final stripeH = courseRect.height / stripeCount;
    for (int i = 0; i < stripeCount; i++) {
      if (i.isEven) {
        canvas.drawRect(
          Rect.fromLTWH(
            courseRect.left,
            courseRect.top + i * stripeH,
            courseRect.width,
            stripeH,
          ),
          Paint()..color = const Color(0xFF13332C),
        );
      }
    }

    // Water hazards
    for (final wRect in hole.waterHazards) {
      final r = Rect.fromLTRB(
        wRect.left * s,
        wRect.top * s,
        wRect.right * s,
        wRect.bottom * s,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(10)),
        Paint()..color = const Color(0xFF0A3D62),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(10)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ArcadeColors.cyan.withValues(alpha: 0.72),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: 'WATER',
          style: TextStyle(
            color: ArcadeColors.cyan.withValues(alpha: 0.45),
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2),
      );
    }

    // Tee pad
    final teePt = Offset(hole.tee.dx * s, hole.tee.dy * s);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: teePt, width: 0.14 * s, height: 0.065 * s),
        const Radius.circular(8),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.10),
    );

    // Cup & Flag
    final cupPt = Offset(hole.cup.dx * s, hole.cup.dy * s);
    final cupR = _MiniGolfEngine.cupR * s;
    canvas.drawCircle(
      cupPt,
      cupR * 1.25,
      Paint()..color = ArcadeColors.emerald.withValues(alpha: 0.22),
    );
    canvas.drawCircle(cupPt, cupR, Paint()..color = const Color(0xFF04080E));
    canvas.drawCircle(
      cupPt,
      cupR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ArcadeColors.emerald.withValues(alpha: 0.8),
    );
    // Flag pole + pennant
    canvas.drawLine(
      cupPt,
      cupPt + Offset(0, -0.095 * s),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = 2,
    );
    final flagPath = Path()
      ..moveTo(cupPt.dx, cupPt.dy - 0.095 * s)
      ..lineTo(cupPt.dx + 0.055 * s, cupPt.dy - 0.075 * s)
      ..lineTo(cupPt.dx, cupPt.dy - 0.055 * s)
      ..close();
    canvas.drawPath(flagPath, Paint()..color = ArcadeColors.coral);

    // Wall rectangles
    for (final rect in hole.wallRects) {
      final r = Rect.fromLTRB(
        rect.left * s,
        rect.top * s,
        rect.right * s,
        rect.bottom * s,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(6)),
        Paint()..color = const Color(0xFF1F2D49),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = ArcadeColors.cyan.withValues(alpha: 0.65),
      );
    }

    // Diagonal segments
    for (final seg in hole.segments) {
      final a = Offset(seg.a.dx * s, seg.a.dy * s);
      final b = Offset(seg.b.dx * s, seg.b.dy * s);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = ArcadeColors.cyan.withValues(alpha: 0.78)
          ..strokeWidth = 0.018 * s
          ..strokeCap = StrokeCap.round,
      );
    }

    // Circular bumpers
    for (int i = 0; i < hole.bumpers.length; i++) {
      final b = hole.bumpers[i];
      final c = Offset(b.center.dx * s, b.center.dy * s);
      final r = b.radius * s;
      final flash = bumperFlash[i] ?? 0.0;
      canvas.drawCircle(
        c,
        r * (1.2 + flash * 0.25),
        Paint()
          ..color = ArcadeColors.amber.withValues(alpha: 0.22 + flash * 0.45),
      );
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF282038));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = flash > 0 ? Colors.white : ArcadeColors.amber,
      );
    }

    // Ball motion trail
    for (int i = 0; i < ballTrail.length; i++) {
      final t = (i + 1) / ballTrail.length;
      canvas.drawCircle(
        Offset(ballTrail[i].dx * s, ballTrail[i].dy * s),
        _MiniGolfEngine.ballR * s * (0.35 + 0.55 * t),
        Paint()
          ..color =
              ArcadeColors.playerColor(activePlayer).withValues(alpha: t * 0.28),
      );
    }

    // Waiting/other players' balls as subtle markers
    for (int i = 0; i < ballPositions.length; i++) {
      if (i == activePlayer || holedPlayers[i]) continue;
      final p = Offset(ballPositions[i].dx * s, ballPositions[i].dy * s);
      final c = ArcadeColors.playerColor(i);
      canvas.drawCircle(
        p,
        _MiniGolfEngine.ballR * s * 0.85,
        Paint()..color = c.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        p,
        _MiniGolfEngine.ballR * s * 0.85,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = c.withValues(alpha: 0.85),
      );
    }

    // Slingshot power ring & dotted trajectory preview
    if (isDragging && dragVel != Offset.zero && !holedPlayers[activePlayer]) {
      final activePos = Offset(
        ballPositions[activePlayer].dx * s,
        ballPositions[activePlayer].dy * s,
      );
      final power =
          (dragVel.distance / _MiniGolfEngine.maxPowerSpeed).clamp(0.0, 1.0);
      final ringColor = power < 0.45
          ? ArcadeColors.emerald
          : power < 0.78
              ? ArcadeColors.amber
              : ArcadeColors.coral;
      canvas.drawCircle(
        activePos,
        _MiniGolfEngine.ballR * s * (1.7 + power * 1.4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = ringColor.withValues(alpha: 0.75),
      );
      for (int i = 0; i < previewPoints.length; i++) {
        final alpha = (1.0 - i / (previewPoints.length + 1)) * 0.85;
        canvas.drawCircle(
          Offset(previewPoints[i].dx * s, previewPoints[i].dy * s),
          3.0,
          Paint()..color = ringColor.withValues(alpha: alpha),
        );
      }
    }

    // Active player ball
    if (!holedPlayers[activePlayer]) {
      final bp = Offset(
        ballPositions[activePlayer].dx * s,
        ballPositions[activePlayer].dy * s,
      );
      final br = _MiniGolfEngine.ballR * s;
      final c = ArcadeColors.playerColor(activePlayer);
      canvas.drawCircle(
        bp + const Offset(0, 2),
        br,
        Paint()..color = Colors.black.withValues(alpha: 0.4),
      );
      canvas.drawCircle(
        bp,
        br * 1.35,
        Paint()..color = c.withValues(alpha: 0.25),
      );
      canvas.drawCircle(bp, br, Paint()..color = Colors.white);
      canvas.drawCircle(
        bp,
        br,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = c,
      );
    }

    _paintNormalizedParticles(canvas, s, particles, popups);
    canvas.restore();

    // Crisp outer rail border
    canvas.drawRRect(
      RRect.fromRectAndRadius(courseRect, const Radius.circular(14)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = ArcadeColors.emerald.withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(covariant _MiniGolfPainter oldDelegate) => true;
}

// ============================================================================
// 2. TABLE TENNIS (GameId.tableTennis)
// ============================================================================

class _TableTennisEngine {
  static const double worldW = 1.0;
  static const double worldH = 1.56;
  static const double tableMarginX = 0.07;
  static const double tableMarginY = 0.06;
  static const double netY = worldH * 0.5;
  static const double paddleHalfW = 0.105;
  static const double paddleHalfH = 0.020;
  static const double ballR = 0.022;
  static const int targetPoints = 7;

  static double predictInterceptX({
    required double bx,
    required double by,
    required double bvx,
    required double bvy,
    required double spin,
    required double targetY,
  }) {
    if (bvy >= 0) return worldW * 0.5;
    var x = bx;
    var y = by;
    var vx = bvx;
    final vy = bvy;
    var s = spin;
    const dt = 0.016;
    const left = tableMarginX + ballR;
    const right = worldW - tableMarginX - ballR;
    for (int i = 0; i < 140; i++) {
      vx += s * 1.15 * dt;
      x += vx * dt;
      y += vy * dt;
      if (x < left) {
        x = left;
        vx = vx.abs();
        s *= -0.7;
      } else if (x > right) {
        x = right;
        vx = -vx.abs();
        s *= -0.7;
      }
      if (y <= targetY) break;
    }
    return x.clamp(
      tableMarginX + paddleHalfW,
      worldW - tableMarginX - paddleHalfW,
    );
  }
}

class TableTennisScreen extends StatefulWidget {
  const TableTennisScreen({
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
  State<TableTennisScreen> createState() => _TableTennisScreenState();
}

class _TableTennisScreenState extends State<TableTennisScreen>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  Duration? _lastTick;
  Timer? _clockTimer;
  Timer? _serveTimer;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  List<int> _scores = <int>[0, 0];
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _statusText = 'Drag your paddle · Slice sideways for spin!';

  // Paddles: [0] = bottom (P1), [1] = top (P2 / Bot)
  Offset _bottomPaddle = const Offset(0.5, 1.41);
  Offset _topPaddle = const Offset(0.5, 0.15);
  Offset _bottomVel = Offset.zero;
  Offset _topVel = Offset.zero;

  Offset _ballPos = const Offset(0.5, 0.78);
  Offset _ballVel = Offset.zero;
  double _ballSpin = 0.0;
  double _rallySpeed = 1.08;
  double _netRipple = 0.0;
  bool _servingPause = true;
  int _serverIndex = 0;

  final Map<int, int> _pointerSide = <int, int>{};
  final List<Offset> _ballTrail = <Offset>[];
  final List<_ArenaParticle> _particles = <_ArenaParticle>[];
  final List<_ArenaPopup> _popups = <_ArenaPopup>[];

  late String _sessionId;

  @override
  void initState() {
    super.initState();
    _initFromConfig();
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.tableTennis);
  }

  void _initFromConfig() {
    final cfg = _resolveArenaConfig(
      meta: GameCatalog.byId(GameId.tableTennis),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatch();
  }

  void _resetMatch() {
    _serveTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'table_tennis_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _bottomPaddle = const Offset(0.5, 1.41);
    _topPaddle = const Offset(0.5, 0.15);
    _bottomVel = Offset.zero;
    _topVel = Offset.zero;
    _pointerSide.clear();
    _particles.clear();
    _popups.clear();
    _serverIndex = 0;
    _scheduleServe(serveToBottom: false);
  }

  void _scheduleServe({required bool serveToBottom}) {
    _serveTimer?.cancel();
    _servingPause = true;
    _ballPos = const Offset(0.5, _TableTennisEngine.netY);
    _ballVel = Offset.zero;
    _ballSpin = 0.0;
    _rallySpeed = 1.06;
    _ballTrail.clear();
    _statusText = _vsBot
        ? 'First to ${_TableTennisEngine.targetPoints} · Drag to return!'
        : 'Simultaneous 2P! Top & Bottom halves active';
    _serveTimer = Timer(const Duration(milliseconds: 580), () {
      if (!mounted || _isFinished) return;
      final dirY = serveToBottom ? 1.0 : -1.0;
      final vx = (_rng.nextDouble() - 0.5) * 0.55;
      final vy = dirY * math.sqrt(math.max(0.4, _rallySpeed * _rallySpeed - vx * vx));
      setState(() {
        _servingPause = false;
        _ballVel = Offset(vx, vy);
      });
    });
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.033);
    if (dt <= 0) return;

    // Decay paddle velocity smoothly when finger isn't moving
    _bottomVel *= math.exp(-10.0 * dt);
    if (!_vsBot) _topVel *= math.exp(-10.0 * dt);

    for (final p in _particles) {
      p.step(dt);
    }
    _particles.removeWhere((p) => !p.alive);
    for (final pop in _popups) {
      pop.step(dt);
    }
    _popups.removeWhere((p) => !p.alive);

    if (_netRipple > 0) {
      _netRipple = math.max(0.0, _netRipple - dt * 3.0);
    }

    if (_isFinished) {
      if (mounted) setState(() {});
      return;
    }

    // Bot AI for top paddle
    if (_vsBot) {
      _stepBotPaddle(dt);
    }

    if (!_servingPause) {
      _stepBallPhysics(dt);
    }

    if (mounted) setState(() {});
  }

  void _stepBotPaddle(double dt) {
    const minX = _TableTennisEngine.tableMarginX + _TableTennisEngine.paddleHalfW;
    const maxX =
        _TableTennisEngine.worldW - _TableTennisEngine.tableMarginX - _TableTennisEngine.paddleHalfW;

    double targetX = _TableTennisEngine.worldW * 0.5;
    double targetY = 0.15;
    double maxSpeed;

    switch (_difficulty) {
      case BotDifficulty.easy:
        maxSpeed = 0.72;
        final wobble = math.sin(_elapsedSeconds * 3.1 + _ballPos.dy * 4) * 0.09;
        targetX = _ballVel.dy < 0 ? _ballPos.dx + wobble : 0.5 + wobble * 0.5;
        targetY = 0.15;
      case BotDifficulty.hard:
        maxSpeed = 1.38;
        if (_ballVel.dy < 0) {
          targetX = _ballPos.dx + _ballVel.dx * 0.12;
          // Aim away from player's paddle slightly
          final awayOffset = _bottomPaddle.dx < 0.5 ? -0.04 : 0.04;
          targetX += awayOffset;
          targetY = _ballPos.dy < 0.45 ? 0.18 : 0.14;
        } else {
          targetX = 0.5 + (_ballPos.dx - 0.5) * 0.35;
          targetY = 0.14;
        }
      case BotDifficulty.superHard:
        maxSpeed = 2.25;
        if (_ballVel.dy < 0) {
          final predictedX = _TableTennisEngine.predictInterceptX(
            bx: _ballPos.dx,
            by: _ballPos.dy,
            bvx: _ballVel.dx,
            bvy: _ballVel.dy,
            spin: _ballSpin,
            targetY: 0.16,
          );
          // Offset paddle hit point to slice away from bottom paddle
          final aimDir = _bottomPaddle.dx < 0.5 ? 1.0 : -1.0;
          targetX = predictedX - aimDir * 0.045;
          targetY = _ballPos.dy < 0.38 ? 0.21 : 0.15;
        } else {
          targetX = 0.5;
          targetY = 0.14;
        }
    }

    targetX = targetX.clamp(minX, maxX);
    targetY = targetY.clamp(0.09, 0.26);

    final dx = targetX - _topPaddle.dx;
    final dy = targetY - _topPaddle.dy;
    final dist = _hypot(dx, dy);
    final step = math.min(dist, maxSpeed * dt);
    if (dist > 1e-5) {
      final vx = (dx / dist) * (step / dt);
      final vy = (dy / dist) * (step / dt);
      _topVel = Offset(vx, vy);
      _topPaddle = Offset(_topPaddle.dx + (dx / dist) * step,
          _topPaddle.dy + (dy / dist) * step);
    } else {
      _topVel = Offset.zero;
    }
  }

  void _stepBallPhysics(double dt) {
    const subSteps = 6;
    final sdt = dt / subSteps;
    const leftWall = _TableTennisEngine.tableMarginX + _TableTennisEngine.ballR;
    const rightWall =
        _TableTennisEngine.worldW - _TableTennisEngine.tableMarginX - _TableTennisEngine.ballR;
    final prevY = _ballPos.dy;

    var x = _ballPos.dx;
    var y = _ballPos.dy;
    var vx = _ballVel.dx;
    var vy = _ballVel.dy;

    for (int s = 0; s < subSteps; s++) {
      // Magnus curve from slice spin
      vx += _ballSpin * 1.15 * sdt;
      x += vx * sdt;
      y += vy * sdt;

      if (x < leftWall) {
        x = leftWall;
        if (vx < 0) {
          vx = -vx * 0.96;
          _ballSpin *= -0.7;
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        }
      } else if (x > rightWall) {
        x = rightWall;
        if (vx > 0) {
          vx = -vx * 0.96;
          _ballSpin *= -0.7;
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        }
      }

      // Paddle collisions
      if (vy > 0) {
        // Bottom paddle
        final hit = _collidePaddle(
          bx: x,
          by: y,
          paddle: _bottomPaddle,
          paddleVel: _bottomVel,
          isBottom: true,
        );
        if (hit != null) {
          x = hit.x;
          y = hit.y;
          vx = hit.vx;
          vy = hit.vy;
          _ballSpin = hit.spin;
          _moveCount++;
          _spawnSpinBurst(Offset(x, y), ArcadeColors.cyan, _ballSpin.abs() > 0.4);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
          ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        }
      } else if (vy < 0) {
        // Top paddle
        final hit = _collidePaddle(
          bx: x,
          by: y,
          paddle: _topPaddle,
          paddleVel: _topVel,
          isBottom: false,
        );
        if (hit != null) {
          x = hit.x;
          y = hit.y;
          vx = hit.vx;
          vy = hit.vy;
          _ballSpin = hit.spin;
          _moveCount++;
          _spawnSpinBurst(Offset(x, y), ArcadeColors.coral, _ballSpin.abs() > 0.4);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        }
      }
    }

    _ballPos = Offset(x, y);
    _ballVel = Offset(vx, vy);
    _ballTrail.add(_ballPos);
    if (_ballTrail.length > 14) _ballTrail.removeAt(0);

    // Net ripple when crossing center
    if ((prevY - _TableTennisEngine.netY) * (y - _TableTennisEngine.netY) <= 0) {
      _netRipple = 1.0;
    }

    // Score check
    if (y < _TableTennisEngine.tableMarginY - 0.02) {
      _onPointScored(0);
    } else if (y > _TableTennisEngine.worldH - _TableTennisEngine.tableMarginY + 0.02) {
      _onPointScored(1);
    }
  }

  ({double x, double y, double vx, double vy, double spin})? _collidePaddle({
    required double bx,
    required double by,
    required Offset paddle,
    required Offset paddleVel,
    required bool isBottom,
  }) {
    const hw = _TableTennisEngine.paddleHalfW;
    const hh = _TableTennisEngine.paddleHalfH;
    const r = _TableTennisEngine.ballR;

    final cx = bx.clamp(paddle.dx - hw, paddle.dx + hw);
    final cy = by.clamp(paddle.dy - hh, paddle.dy + hh);
    final dx = bx - cx;
    final dy = by - cy;
    if (dx * dx + dy * dy > r * r) return null;

    _rallySpeed = math.min(2.45, _rallySpeed + 0.075);
    final hitOffset = ((bx - paddle.dx) / hw).clamp(-1.0, 1.0);
    final sliceBonus = (paddleVel.dx.abs() > 0.45) ? 0.12 : 0.0;
    final targetSpeed = _rallySpeed + sliceBonus;

    final newVx =
        (hitOffset * targetSpeed * 0.72 + paddleVel.dx * 0.30).clamp(-1.75, 1.75);
    final vyMag =
        math.sqrt(math.max(0.35, targetSpeed * targetSpeed - newVx * newVx));
    final newVy = isBottom ? -vyMag : vyMag;
    final newSpin =
        (_ballSpin * 0.28 + paddleVel.dx * 0.92 + hitOffset * 0.24).clamp(-1.9, 1.9);
    final outY = isBottom ? paddle.dy - hh - r - 0.002 : paddle.dy + hh + r + 0.002;
    return (x: bx, y: outY, vx: newVx, vy: newVy, spin: newSpin);
  }

  void _spawnSpinBurst(Offset pos, Color color, bool heavySlice) {
    final count = heavySlice ? 14 : 7;
    for (int i = 0; i < count; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.16 + _rng.nextDouble() * 0.35;
      _particles.add(_ArenaParticle(
        x: pos.dx,
        y: pos.dy,
        vx: math.cos(a) * spd,
        vy: math.sin(a) * spd,
        radius: 0.007,
        color: heavySlice ? ArcadeColors.amber : color,
        maxLife: 0.35,
      ));
    }
    if (heavySlice) {
      _popups.add(_ArenaPopup(
        x: pos.dx,
        y: pos.dy,
        text: 'SLICE!',
        color: ArcadeColors.amber,
        maxLife: 0.65,
      ));
    }
  }

  void _onPointScored(int scorer) {
    _scores[scorer]++;
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);

    final color = ArcadeColors.playerColor(scorer);
    _popups.add(_ArenaPopup(
      x: _ballPos.dx.clamp(0.2, 0.8),
      y: scorer == 0 ? 0.25 : _TableTennisEngine.worldH - 0.25,
      text: 'POINT!',
      color: color,
    ));

    if (_scores[scorer] >= _TableTennisEngine.targetPoints) {
      _finishMatch(scorer);
      return;
    }

    final totalPts = _scores[0] + _scores[1];
    if (totalPts % 2 == 0) _serverIndex = 1 - _serverIndex;
    _scheduleServe(serveToBottom: _serverIndex == 1);
  }

  Future<void> _finishMatch(int winner) async {
    _isFinished = true;
    _winnerIndex = winner;
    final names = _buildDisplayNames(
      playerCount: 2,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    _victorySummary =
        '${names[winner]} wins ${_scores[0]}–${_scores[1]} in table tennis!';
    _showVictoryOverlay = true;
    ArcadeAudioService.instance.playSfx(
      winner == 0 || !_vsBot ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.tableTennis,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: _winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  void _handlePointer(int pointerId, Offset localPos, Size size, {bool isDown = false}) {
    if (_isFinished) return;
    final scale = size.width / _TableTennisEngine.worldW;
    final wx = localPos.dx / scale;
    final wy = localPos.dy / scale;

    int side;
    if (_vsBot) {
      side = 0; // Always bottom paddle vs bot
    } else {
      if (isDown) {
        side = wy < _TableTennisEngine.netY ? 1 : 0;
        _pointerSide[pointerId] = side;
      } else {
        side = _pointerSide[pointerId] ?? (wy < _TableTennisEngine.netY ? 1 : 0);
      }
    }

    const minX = _TableTennisEngine.tableMarginX + _TableTennisEngine.paddleHalfW;
    const maxX =
        _TableTennisEngine.worldW - _TableTennisEngine.tableMarginX - _TableTennisEngine.paddleHalfW;
    final clampedX = wx.clamp(minX, maxX);

    if (side == 0) {
      final clampedY = wy.clamp(1.26, _TableTennisEngine.worldH - 0.08);
      final next = Offset(clampedX, clampedY);
      if (!isDown) {
        _bottomVel = Offset(
          ((next.dx - _bottomPaddle.dx) * 45).clamp(-2.8, 2.8),
          ((next.dy - _bottomPaddle.dy) * 45).clamp(-2.2, 2.2),
        );
      }
      _bottomPaddle = next;
    } else {
      final clampedY = wy.clamp(0.08, 0.30);
      final next = Offset(clampedX, clampedY);
      if (!isDown) {
        _topVel = Offset(
          ((next.dx - _topPaddle.dx) * 45).clamp(-2.8, 2.8),
          ((next.dy - _topPaddle.dy) * 45).clamp(-2.2, 2.2),
        );
      }
      _topPaddle = next;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clockTimer?.cancel();
    _serveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.tableTennis);
    final names = _buildDisplayNames(
      playerCount: 2,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: 0,
      playerCount: 2,
      scores: _scores,
      playerNames: names,
      scoreUnit: 'pts',
      vsBot: _vsBot,
      difficulty: _difficulty,
      statusBanner: _statusText,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(_resetMatch),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatch();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      extraControl: const ArcadeIconPill(
        icon: Icons.sports_tennis_rounded,
        onTap: null,
        badgeText: 'First to 7',
        color: ArcadeColors.cyan,
      ),
      board: Center(
        child: AspectRatio(
          aspectRatio: _TableTennisEngine.worldW / _TableTennisEngine.worldH,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) =>
                    _handlePointer(e.pointer, e.localPosition, size, isDown: true),
                onPointerMove: (e) =>
                    _handlePointer(e.pointer, e.localPosition, size),
                onPointerUp: (e) => _pointerSide.remove(e.pointer),
                onPointerCancel: (e) => _pointerSide.remove(e.pointer),
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: ArcadeColors.cyan.withValues(alpha: 0.45),
                      width: 1.8,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: ArcadeColors.cyan.withValues(alpha: 0.16),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _TableTennisPainter(
                        bottomPaddle: _bottomPaddle,
                        topPaddle: _topPaddle,
                        ballPos: _ballPos,
                        ballSpin: _ballSpin,
                        ballTrail: _ballTrail,
                        netRipple: _netRipple,
                        particles: _particles,
                        popups: _popups,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TableTennisPainter extends CustomPainter {
  _TableTennisPainter({
    required this.bottomPaddle,
    required this.topPaddle,
    required this.ballPos,
    required this.ballSpin,
    required this.ballTrail,
    required this.netRipple,
    required this.particles,
    required this.popups,
  });

  final Offset bottomPaddle;
  final Offset topPaddle;
  final Offset ballPos;
  final double ballSpin;
  final List<Offset> ballTrail;
  final double netRipple;
  final List<_ArenaParticle> particles;
  final List<_ArenaPopup> popups;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _TableTennisEngine.worldW;
    final mx = _TableTennisEngine.tableMarginX * s;
    final my = _TableTennisEngine.tableMarginY * s;

    // Arena background
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF070C17));

    // Table surface
    final tableRect = Rect.fromLTRB(mx, my, size.width - mx, size.height - my);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tableRect, const Radius.circular(10)),
      Paint()..color = const Color(0xFF0C223D),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(tableRect, const Radius.circular(10)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withValues(alpha: 0.78),
    );

    // Center service line
    canvas.drawLine(
      Offset(size.width * 0.5, my),
      Offset(size.width * 0.5, size.height - my),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
        ..strokeWidth = 1.6,
    );

    // Net across center
    final netY = _TableTennisEngine.netY * s;
    final netPaint = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.55 + netRipple * 0.45)
      ..strokeWidth = 3.2 + netRipple * 2.5;
    canvas.drawLine(
      Offset(mx - 6, netY),
      Offset(size.width - mx + 6, netY),
      netPaint,
    );
    // Net mesh dashes
    for (double x = mx; x < size.width - mx; x += 12) {
      canvas.drawLine(
        Offset(x, netY - 5),
        Offset(x, netY + 5),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.25)
          ..strokeWidth = 1,
      );
    }

    // Ball 3D height arc based on distance from net
    final distFromNet = (ballPos.dy - _TableTennisEngine.netY).abs();
    final arcHeight = (1.0 - (distFromNet / 0.52).clamp(0.0, 1.0)) * 0.45;

    // Glowing ball trail
    for (int i = 0; i < ballTrail.length; i++) {
      final t = (i + 1) / ballTrail.length;
      final pt = Offset(ballTrail[i].dx * s, ballTrail[i].dy * s);
      final trailColor =
          ballSpin.abs() > 0.45 ? ArcadeColors.amber : ArcadeColors.cyan;
      canvas.drawCircle(
        pt,
        _TableTennisEngine.ballR * s * (0.25 + 0.65 * t),
        Paint()..color = trailColor.withValues(alpha: t * 0.34),
      );
    }

    // Ball shadow & ball
    final bp = Offset(ballPos.dx * s, ballPos.dy * s);
    final br = _TableTennisEngine.ballR * s * (1.0 + arcHeight * 0.42);
    canvas.drawCircle(
      bp + Offset(4 + arcHeight * 10, 6 + arcHeight * 12),
      _TableTennisEngine.ballR * s * 0.85,
      Paint()..color = Colors.black.withValues(alpha: 0.38),
    );
    canvas.drawCircle(
      bp,
      br * 1.45,
      Paint()
        ..color = (ballSpin.abs() > 0.45 ? ArcadeColors.amber : Colors.white)
            .withValues(alpha: 0.22),
    );
    canvas.drawCircle(bp, br, Paint()..color = Colors.white);

    // Paddles
    _drawPaddle(canvas, s, topPaddle, ArcadeColors.coral, isTop: true);
    _drawPaddle(canvas, s, bottomPaddle, ArcadeColors.cyan, isTop: false);

    _paintNormalizedParticles(canvas, s, particles, popups);
  }

  void _drawPaddle(
    Canvas canvas,
    double s,
    Offset pos,
    Color color, {
    required bool isTop,
  }) {
    final center = Offset(pos.dx * s, pos.dy * s);
    final hw = _TableTennisEngine.paddleHalfW * s;
    final hh = _TableTennisEngine.paddleHalfH * s;
    final rect = Rect.fromCenter(center: center, width: hw * 2, height: hh * 2);

    // Handle stub
    final handleOffset = isTop ? -hh * 1.45 : hh * 1.45;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center + Offset(0, handleOffset),
          width: hw * 0.28,
          height: hh * 1.5,
        ),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF8B5E3C),
    );

    // Neon glow + rubber blade
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(4), const Radius.circular(12)),
      Paint()..color = color.withValues(alpha: 0.28),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(10)),
      Paint()..color = color,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(2.5), const Radius.circular(8)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.65),
    );
  }

  @override
  bool shouldRepaint(covariant _TableTennisPainter oldDelegate) => true;
}

// ============================================================================
// 3. AIR HOCKEY (GameId.airHockey)
// ============================================================================

class _AirHockeyEngine {
  static const double worldW = 1.0;
  static const double worldH = 1.56;
  static const double wall = 0.032;
  static const double cornerR = 0.14;
  static const double goalHalfW = 0.185;
  static const double strikerR = 0.066;
  static const double puckR = 0.043;
  static const double maxPuckSpeed = 2.65;
  static const int targetGoals = 7;

  static ({
    Offset puckPos,
    Offset puckVel,
    bool hitWall,
    bool hitStriker,
    int? goalFor,
  }) stepPhysics({
    required Offset puckPos,
    required Offset puckVel,
    required Offset bottomStriker,
    required Offset bottomVel,
    required Offset topStriker,
    required Offset topVel,
    required double dt,
  }) {
    var px = puckPos.dx;
    var py = puckPos.dy;
    var vx = puckVel.dx;
    var vy = puckVel.dy;
    var hitWall = false;
    var hitStriker = false;
    int? goalFor;

    const subSteps = 8;
    final sdt = dt / subSteps;

    for (int s = 0; s < subSteps; s++) {
      px += vx * sdt;
      py += vy * sdt;

      final inGoalMouth = (px - worldW * 0.5).abs() < goalHalfW - puckR * 0.35;

      // Top & Bottom wall / Goal check
      if (py < wall - puckR * 0.45 && inGoalMouth) {
        goalFor = 0; // Bottom player scored!
        break;
      }
      if (py > worldH - wall + puckR * 0.45 && inGoalMouth) {
        goalFor = 1; // Top player scored!
        break;
      }

      if (!inGoalMouth) {
        if (py < wall + puckR) {
          py = wall + puckR;
          if (vy < 0) {
            vy = -vy * 0.90;
            hitWall = true;
          }
        } else if (py > worldH - wall - puckR) {
          py = worldH - wall - puckR;
          if (vy > 0) {
            vy = -vy * 0.90;
            hitWall = true;
          }
        }
      }

      // Side walls
      if (px < wall + puckR) {
        px = wall + puckR;
        if (vx < 0) {
          vx = -vx * 0.90;
          hitWall = true;
        }
      } else if (px > worldW - wall - puckR) {
        px = worldW - wall - puckR;
        if (vx > 0) {
          vx = -vx * 0.90;
          hitWall = true;
        }
      }

      // Rounded corner arcs so puck never wedges in corners
      const innerLeft = wall + cornerR;
      const innerRight = worldW - wall - cornerR;
      const innerTop = wall + cornerR;
      const innerBottom = worldH - wall - cornerR;
      const cornerCenters = <Offset>[
        Offset(innerLeft, innerTop),
        Offset(innerRight, innerTop),
        Offset(innerLeft, innerBottom),
        Offset(innerRight, innerBottom),
      ];
      for (int ci = 0; ci < 4; ci++) {
        final cc = cornerCenters[ci];
        final isLeft = ci.isEven;
        final isTop = ci < 2;
        final inQuadrant =
            (isLeft ? px < cc.dx : px > cc.dx) && (isTop ? py < cc.dy : py > cc.dy);
        if (inQuadrant) {
          final dx = px - cc.dx;
          final dy = py - cc.dy;
          final dist = _hypot(dx, dy);
          const maxDist = cornerR - puckR;
          if (dist > maxDist && dist > 1e-6) {
            final nx = -dx / dist; // inward normal
            final ny = -dy / dist;
            px = cc.dx + (dx / dist) * maxDist;
            py = cc.dy + (dy / dist) * maxDist;
            final dot = vx * nx + vy * ny;
            if (dot < 0) {
              vx -= 1.88 * dot * nx;
              vy -= 1.88 * dot * ny;
              hitWall = true;
            }
          }
        }
      }

      // Striker collisions
      for (final pair in <(Offset, Offset)>[
        (bottomStriker, bottomVel),
        (topStriker, topVel),
      ]) {
        final sp = pair.$1;
        final sv = pair.$2;
        final dx = px - sp.dx;
        final dy = py - sp.dy;
        const minR = strikerR + puckR;
        final distSq = dx * dx + dy * dy;
        if (distSq < minR * minR) {
          final dist = math.max(1e-5, math.sqrt(distSq));
          final nx = dx / dist;
          final ny = dy / dist;
          px = sp.dx + nx * (minR + 0.001);
          py = sp.dy + ny * (minR + 0.001);

          final rvx = vx - sv.dx;
          final rvy = vy - sv.dy;
          final relNormal = rvx * nx + rvy * ny;
          if (relNormal < 0) {
            const restitution = 0.92;
            vx -= (1 + restitution) * relNormal * nx;
            vy -= (1 + restitution) * relNormal * ny;
            // Extra mallet impulse
            vx += sv.dx * 0.25;
            vy += sv.dy * 0.25;
            hitStriker = true;
          } else if (_hypot(vx, vy) < 0.2) {
            vx += nx * 0.35;
            vy += ny * 0.35;
          }
        }
      }

      // Clamp max puck speed & apply low air-table friction
      final spd = _hypot(vx, vy);
      if (spd > maxPuckSpeed) {
        vx = (vx / spd) * maxPuckSpeed;
        vy = (vy / spd) * maxPuckSpeed;
      }
      final damp = math.exp(-0.42 * sdt);
      vx *= damp;
      vy *= damp;
    }

    return (
      puckPos: Offset(px, py),
      puckVel: Offset(vx, vy),
      hitWall: hitWall,
      hitStriker: hitStriker,
      goalFor: goalFor,
    );
  }
}

class AirHockeyScreen extends StatefulWidget {
  const AirHockeyScreen({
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
  State<AirHockeyScreen> createState() => _AirHockeyScreenState();
}

class _AirHockeyScreenState extends State<AirHockeyScreen>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  Duration? _lastTick;
  Timer? _clockTimer;
  Timer? _faceoffTimer;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  List<int> _scores = <int>[0, 0];
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _statusText = 'Drag striker in your half · First to 7 goals!';

  Offset _bottomStriker = const Offset(0.5, 1.32);
  Offset _topStriker = const Offset(0.5, 0.24);
  Offset _bottomVel = Offset.zero;
  Offset _topVel = Offset.zero;

  Offset _puckPos = const Offset(0.5, 0.78);
  Offset _puckVel = Offset.zero;
  bool _faceoffPause = false;

  // True multi-touch pointer routing: pointerId -> player side (0 = bottom, 1 = top)
  final Map<int, int> _pointerToSide = <int, int>{};
  final List<Offset> _puckTrail = <Offset>[];
  final List<_ArenaParticle> _particles = <_ArenaParticle>[];
  final List<_ArenaPopup> _popups = <_ArenaPopup>[];
  double _goalFlashTop = 0.0;
  double _goalFlashBottom = 0.0;

  late String _sessionId;

  @override
  void initState() {
    super.initState();
    _initFromConfig();
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.airHockey);
  }

  void _initFromConfig() {
    final cfg = _resolveArenaConfig(
      meta: GameCatalog.byId(GameId.airHockey),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatch();
  }

  void _resetMatch() {
    _faceoffTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'air_hockey_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _bottomStriker = const Offset(0.5, 1.32);
    _topStriker = const Offset(0.5, 0.24);
    _bottomVel = Offset.zero;
    _topVel = Offset.zero;
    _puckPos = const Offset(0.5, _AirHockeyEngine.worldH * 0.5);
    _puckVel = Offset.zero;
    _faceoffPause = false;
    _pointerToSide.clear();
    _puckTrail.clear();
    _particles.clear();
    _popups.clear();
    _goalFlashTop = 0.0;
    _goalFlashBottom = 0.0;
    _statusText = _vsBot
        ? 'Drag your neon striker · First to 7 goals!'
        : 'Simultaneous 2P multi-touch! Both halves live!';
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.033);
    if (dt <= 0) return;

    _bottomVel *= math.exp(-12.0 * dt);
    if (!_vsBot) _topVel *= math.exp(-12.0 * dt);

    for (final p in _particles) {
      p.step(dt);
    }
    _particles.removeWhere((p) => !p.alive);
    for (final pop in _popups) {
      pop.step(dt);
    }
    _popups.removeWhere((p) => !p.alive);

    if (_goalFlashTop > 0) _goalFlashTop = math.max(0, _goalFlashTop - dt * 1.8);
    if (_goalFlashBottom > 0) {
      _goalFlashBottom = math.max(0, _goalFlashBottom - dt * 1.8);
    }

    if (_isFinished) {
      if (mounted) setState(() {});
      return;
    }

    if (_vsBot) {
      _stepBotStriker(dt);
    }

    if (!_faceoffPause) {
      final res = _AirHockeyEngine.stepPhysics(
        puckPos: _puckPos,
        puckVel: _puckVel,
        bottomStriker: _bottomStriker,
        bottomVel: _bottomVel,
        topStriker: _topStriker,
        topVel: _topVel,
        dt: dt,
      );
      _puckPos = res.puckPos;
      _puckVel = res.puckVel;
      _puckTrail.add(_puckPos);
      if (_puckTrail.length > 10) _puckTrail.removeAt(0);

      if (res.hitWall) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      }
      if (res.hitStriker) {
        _moveCount++;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      }
      if (res.goalFor != null) {
        _onGoal(res.goalFor!);
      }
    }

    if (mounted) setState(() {});
  }

  void _stepBotStriker(double dt) {
    const minX = _AirHockeyEngine.wall + _AirHockeyEngine.strikerR;
    const maxX =
        _AirHockeyEngine.worldW - _AirHockeyEngine.wall - _AirHockeyEngine.strikerR;
    const minY = _AirHockeyEngine.wall + _AirHockeyEngine.strikerR;
    const maxY = _AirHockeyEngine.worldH * 0.5 - _AirHockeyEngine.strikerR;

    double targetX = 0.5;
    double targetY = 0.22;
    double maxSpeed;

    final puckInTopHalf = _puckPos.dy <= _AirHockeyEngine.worldH * 0.5;

    switch (_difficulty) {
      case BotDifficulty.easy:
        maxSpeed = 0.82;
        if (puckInTopHalf) {
          targetX = _puckPos.dx + math.sin(_elapsedSeconds * 2.5) * 0.06;
          targetY = math.min(_puckPos.dy - 0.04, maxY);
        } else {
          targetX = 0.5 + (_puckPos.dx - 0.5) * 0.45;
          targetY = 0.20;
        }
      case BotDifficulty.hard:
        maxSpeed = 1.48;
        if (puckInTopHalf && _puckPos.dy > 0.14) {
          // Attack puck toward bottom goal
          final toGoalX = 0.5 - _puckPos.dx;
          final toGoalY = _AirHockeyEngine.worldH - _puckPos.dy;
          final d = _hypot(toGoalX, toGoalY);
          targetX = _puckPos.dx - (toGoalX / d) * 0.08;
          targetY = _puckPos.dy - (toGoalY / d) * 0.08;
        } else {
          targetX = _puckPos.dx.clamp(0.28, 0.72);
          targetY = 0.20;
        }
      case BotDifficulty.superHard:
        maxSpeed = 2.25;
        if (_puckVel.dy < -0.55 && !puckInTopHalf) {
          // Predictive intercept near crease
          final t = ((0.22 - _puckPos.dy) / _puckVel.dy).clamp(0.0, 0.65);
          targetX = (_puckPos.dx + _puckVel.dx * t).clamp(0.24, 0.76);
          targetY = 0.20;
        } else if (puckInTopHalf) {
          if (_puckPos.dy < _topStriker.dy - 0.02) {
            // Retreat above puck before striking so we don't own-goal
            targetX = _puckPos.dx < 0.5 ? _puckPos.dx + 0.14 : _puckPos.dx - 0.14;
            targetY = 0.12;
          } else {
            // Aim toward corner of bottom goal or bank shot if bottom striker guards center
            final aimGoalX = _bottomStriker.dx > 0.5 ? 0.36 : 0.64;
            final gx = aimGoalX - _puckPos.dx;
            final gy = _AirHockeyEngine.worldH - _puckPos.dy;
            final gd = _hypot(gx, gy);
            targetX = _puckPos.dx - (gx / gd) * 0.05;
            targetY = _puckPos.dy - (gy / gd) * 0.05;
          }
        } else {
          targetX = 0.5 + (_puckPos.dx - 0.5) * 0.35;
          targetY = 0.22;
        }
    }

    targetX = targetX.clamp(minX, maxX);
    targetY = targetY.clamp(minY, maxY);
    final dx = targetX - _topStriker.dx;
    final dy = targetY - _topStriker.dy;
    final dist = _hypot(dx, dy);
    final step = math.min(dist, maxSpeed * dt);
    if (dist > 1e-5) {
      final vx = (dx / dist) * (step / dt);
      final vy = (dy / dist) * (step / dt);
      _topVel = Offset(vx, vy);
      _topStriker = Offset(
        _topStriker.dx + (dx / dist) * step,
        _topStriker.dy + (dy / dist) * step,
      );
    } else {
      _topVel = Offset.zero;
    }
  }

  void _onGoal(int scorer) {
    _scores[scorer]++;
    _faceoffPause = true;
    _puckVel = Offset.zero;
    final color = ArcadeColors.playerColor(scorer);
    if (scorer == 0) {
      _goalFlashTop = 1.0;
    } else {
      _goalFlashBottom = 1.0;
    }

    final burstY = scorer == 0 ? 0.06 : _AirHockeyEngine.worldH - 0.06;
    for (int i = 0; i < 28; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final spd = 0.25 + _rng.nextDouble() * 0.75;
      _particles.add(_ArenaParticle(
        x: _puckPos.dx.clamp(0.32, 0.68),
        y: burstY,
        vx: math.cos(a) * spd,
        vy: math.sin(a) * spd,
        radius: 0.010 + _rng.nextDouble() * 0.008,
        color: color,
        maxLife: 0.55 + _rng.nextDouble() * 0.25,
      ));
    }
    _popups.add(_ArenaPopup(
      x: 0.5,
      y: scorer == 0 ? 0.30 : _AirHockeyEngine.worldH - 0.30,
      text: 'GOAL!',
      color: color,
    ));

    ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);

    if (_scores[scorer] >= _AirHockeyEngine.targetGoals) {
      _finishMatch(scorer);
      return;
    }

    _faceoffTimer?.cancel();
    _faceoffTimer = Timer(const Duration(milliseconds: 780), () {
      if (!mounted || _isFinished) return;
      setState(() {
        _faceoffPause = false;
        _puckTrail.clear();
        // Drop puck slightly in conceded player's half
        _puckPos = Offset(
          0.5,
          scorer == 0
              ? _AirHockeyEngine.worldH * 0.40
              : _AirHockeyEngine.worldH * 0.60,
        );
        _puckVel = Offset((_rng.nextDouble() - 0.5) * 0.15, 0);
      });
    });
  }

  Future<void> _finishMatch(int winner) async {
    _isFinished = true;
    _winnerIndex = winner;
    final names = _buildDisplayNames(
      playerCount: 2,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    _victorySummary =
        '${names[winner]} wins the air hockey match ${_scores[0]}–${_scores[1]}!';
    _showVictoryOverlay = true;
    ArcadeAudioService.instance.playSfx(
      winner == 0 || !_vsBot ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.airHockey,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: _winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  void _handlePointer(int pointerId, Offset localPos, Size size, {bool isDown = false}) {
    if (_isFinished) return;
    final scale = size.width / _AirHockeyEngine.worldW;
    final wx = localPos.dx / scale;
    final wy = localPos.dy / scale;
    const midY = _AirHockeyEngine.worldH * 0.5;

    int side;
    if (_vsBot) {
      side = 0;
    } else {
      if (isDown) {
        side = wy < midY ? 1 : 0;
        _pointerToSide[pointerId] = side;
      } else {
        side = _pointerToSide[pointerId] ?? (wy < midY ? 1 : 0);
      }
    }

    const minX = _AirHockeyEngine.wall + _AirHockeyEngine.strikerR;
    const maxX =
        _AirHockeyEngine.worldW - _AirHockeyEngine.wall - _AirHockeyEngine.strikerR;
    final clampedX = wx.clamp(minX, maxX);

    if (side == 0) {
      const minY = midY + _AirHockeyEngine.strikerR;
      const maxY =
          _AirHockeyEngine.worldH - _AirHockeyEngine.wall - _AirHockeyEngine.strikerR;
      final next = Offset(clampedX, wy.clamp(minY, maxY));
      if (!isDown) {
        _bottomVel = Offset(
          ((next.dx - _bottomStriker.dx) * 48).clamp(-2.8, 2.8),
          ((next.dy - _bottomStriker.dy) * 48).clamp(-2.8, 2.8),
        );
      }
      _bottomStriker = next;
    } else {
      const minY = _AirHockeyEngine.wall + _AirHockeyEngine.strikerR;
      const maxY = midY - _AirHockeyEngine.strikerR;
      final next = Offset(clampedX, wy.clamp(minY, maxY));
      if (!isDown) {
        _topVel = Offset(
          ((next.dx - _topStriker.dx) * 48).clamp(-2.8, 2.8),
          ((next.dy - _topStriker.dy) * 48).clamp(-2.8, 2.8),
        );
      }
      _topStriker = next;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clockTimer?.cancel();
    _faceoffTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.airHockey);
    final names = _buildDisplayNames(
      playerCount: 2,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: 0,
      playerCount: 2,
      scores: _scores,
      playerNames: names,
      scoreUnit: 'goals',
      vsBot: _vsBot,
      difficulty: _difficulty,
      statusBanner: _statusText,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(_resetMatch),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatch();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      extraControl: const ArcadeIconPill(
        icon: Icons.sports_hockey_rounded,
        onTap: null,
        badgeText: 'First to 7',
        color: ArcadeColors.coral,
      ),
      board: Center(
        child: AspectRatio(
          aspectRatio: _AirHockeyEngine.worldW / _AirHockeyEngine.worldH,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) =>
                    _handlePointer(e.pointer, e.localPosition, size, isDown: true),
                onPointerMove: (e) =>
                    _handlePointer(e.pointer, e.localPosition, size),
                onPointerUp: (e) => _pointerToSide.remove(e.pointer),
                onPointerCancel: (e) => _pointerToSide.remove(e.pointer),
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: ArcadeColors.coral.withValues(alpha: 0.45),
                      width: 1.8,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _AirHockeyPainter(
                        bottomStriker: _bottomStriker,
                        topStriker: _topStriker,
                        puckPos: _puckPos,
                        puckTrail: _puckTrail,
                        goalFlashTop: _goalFlashTop,
                        goalFlashBottom: _goalFlashBottom,
                        particles: _particles,
                        popups: _popups,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AirHockeyPainter extends CustomPainter {
  _AirHockeyPainter({
    required this.bottomStriker,
    required this.topStriker,
    required this.puckPos,
    required this.puckTrail,
    required this.goalFlashTop,
    required this.goalFlashBottom,
    required this.particles,
    required this.popups,
  });

  final Offset bottomStriker;
  final Offset topStriker;
  final Offset puckPos;
  final List<Offset> puckTrail;
  final double goalFlashTop;
  final double goalFlashBottom;
  final List<_ArenaParticle> particles;
  final List<_ArenaPopup> popups;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _AirHockeyEngine.worldW;
    final w = _AirHockeyEngine.wall * s;
    final cr = _AirHockeyEngine.cornerR * s;
    final rinkRect = Rect.fromLTRB(w, w, size.width - w, size.height - w);
    final rinkRRect = RRect.fromRectAndRadius(rinkRect, Radius.circular(cr));

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF070B15));
    canvas.drawRRect(rinkRRect, Paint()..color = const Color(0xFF0D172B));

    canvas.save();
    canvas.clipRRect(rinkRRect);

    // Center line & faceoff circle
    final midY = size.height * 0.5;
    canvas.drawLine(
      Offset(w, midY),
      Offset(size.width - w, midY),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.42)
        ..strokeWidth = 2.4,
    );
    canvas.drawCircle(
      Offset(size.width * 0.5, midY),
      0.16 * s,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ArcadeColors.cyan.withValues(alpha: 0.35),
    );

    // Goal creases
    final goalR = _AirHockeyEngine.goalHalfW * s;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(size.width * 0.5, w), radius: goalR),
      0,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ArcadeColors.coral.withValues(alpha: 0.5),
    );
    canvas.drawArc(
      Rect.fromCircle(
          center: Offset(size.width * 0.5, size.height - w), radius: goalR),
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ArcadeColors.cyan.withValues(alpha: 0.5),
    );

    // Puck trail
    for (int i = 0; i < puckTrail.length; i++) {
      final t = (i + 1) / puckTrail.length;
      canvas.drawCircle(
        Offset(puckTrail[i].dx * s, puckTrail[i].dy * s),
        _AirHockeyEngine.puckR * s * (0.3 + 0.65 * t),
        Paint()..color = ArcadeColors.amber.withValues(alpha: t * 0.25),
      );
    }

    // Puck
    final pp = Offset(puckPos.dx * s, puckPos.dy * s);
    final pr = _AirHockeyEngine.puckR * s;
    canvas.drawCircle(
      pp,
      pr * 1.35,
      Paint()..color = ArcadeColors.amber.withValues(alpha: 0.25),
    );
    canvas.drawCircle(pp, pr, Paint()..color = ArcadeColors.amber);
    canvas.drawCircle(
      pp,
      pr * 0.52,
      Paint()..color = Colors.white.withValues(alpha: 0.8),
    );

    // Strikers
    _drawStriker(canvas, s, topStriker, ArcadeColors.coral);
    _drawStriker(canvas, s, bottomStriker, ArcadeColors.cyan);

    _paintNormalizedParticles(canvas, s, particles, popups);
    canvas.restore();

    // Rink neon rails
    canvas.drawRRect(
      rinkRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = ArcadeColors.cyan.withValues(alpha: 0.65),
    );

    // Goal mouth cutouts
    final gx1 = (0.5 - _AirHockeyEngine.goalHalfW) * s;
    final gx2 = (0.5 + _AirHockeyEngine.goalHalfW) * s;
    canvas.drawLine(
      Offset(gx1, w),
      Offset(gx2, w),
      Paint()
        ..color = goalFlashTop > 0 ? ArcadeColors.cyan : const Color(0xFF04070E)
        ..strokeWidth = 6 + goalFlashTop * 6,
    );
    canvas.drawLine(
      Offset(gx1, size.height - w),
      Offset(gx2, size.height - w),
      Paint()
        ..color =
            goalFlashBottom > 0 ? ArcadeColors.coral : const Color(0xFF04070E)
        ..strokeWidth = 6 + goalFlashBottom * 6,
    );
  }

  void _drawStriker(Canvas canvas, double s, Offset pos, Color color) {
    final c = Offset(pos.dx * s, pos.dy * s);
    final r = _AirHockeyEngine.strikerR * s;
    canvas.drawCircle(
      c,
      r * 1.24,
      Paint()..color = color.withValues(alpha: 0.26),
    );
    canvas.drawCircle(c, r, Paint()..color = color);
    canvas.drawCircle(
      c,
      r * 0.65,
      Paint()..color = const Color(0xFF10192D),
    );
    canvas.drawCircle(
      c,
      r * 0.34,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _AirHockeyPainter oldDelegate) => true;
}

// ============================================================================
// 4. HOOPS SHOOTOUT / BASKETBALL (GameId.basketball)
// ============================================================================

class _BasketballEngine {
  static const double worldW = 1.0;
  static const double worldH = 1.38;
  static const double gravity = 2.68;
  static const double ballR = 0.044;
  static const double rimHalfW = 0.068;
  static const double rimPinR = 0.013;
  static const double floorY = 1.25;
  static const int shotsPerPlayer = 8;
  static const Offset startPos = Offset(0.18, 1.01);

  static Offset hoopCenterForShot(int shotIndex, double animTime) {
    const baseX = 0.76;
    const baseY = 0.44;
    if (shotIndex < 3) return const Offset(baseX, baseY);
    if (shotIndex < 6) {
      return Offset(
        baseX + math.sin(animTime * 1.7) * 0.042,
        baseY + math.cos(animTime * 1.3) * 0.036,
      );
    }
    return Offset(
      baseX + math.sin(animTime * 2.4) * 0.065,
      baseY + math.sin(animTime * 3.1) * 0.065,
    );
  }

  /// Solves initial launch velocity to hit moving hoop cleanly with high arc.
  static Offset chooseBotShot({
    required math.Random rng,
    required BotDifficulty difficulty,
    required int shotIndex,
    required double animTime,
  }) {
    const flightT = 0.72;
    final futureHoop = hoopCenterForShot(shotIndex, animTime + flightT);
    final target = Offset(futureHoop.dx, futureHoop.dy - 0.015);
    final idealVx = (target.dx - startPos.dx) / flightT;
    final idealVy =
        (target.dy - startPos.dy - 0.5 * gravity * flightT * flightT) / flightT;

    final sigma = switch (difficulty) {
      BotDifficulty.easy => 0.22,
      BotDifficulty.hard => 0.085,
      BotDifficulty.superHard => 0.022,
    };
    return Offset(
      idealVx + _gaussianNoise(rng, sigma),
      idealVy + _gaussianNoise(rng, sigma * 1.15),
    );
  }
}

class BasketballScreen extends StatefulWidget {
  const BasketballScreen({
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
  State<BasketballScreen> createState() => _BasketballScreenState();
}

class _BasketballScreenState extends State<BasketballScreen>
    with SingleTickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  Duration? _lastTick;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _nextTurnTimer;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late List<int> _scores;
  late List<int> _shotsTaken;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _animTime = 0.0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _statusText = 'Flick up or drag-aim toward the hoop!';

  Offset _ballPos = _BasketballEngine.startPos;
  Offset _ballVel = Offset.zero;
  double _ballRotation = 0.0;
  double _flightTime = 0.0;
  bool _isFlying = false;
  bool _touchedRimOrBoard = false;
  bool _scoredThisShot = false;
  double _netSway = 0.0;

  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  final List<Offset> _ballTrail = <Offset>[];
  final List<_ArenaParticle> _particles = <_ArenaParticle>[];
  final List<_ArenaPopup> _popups = <_ArenaPopup>[];

  late String _sessionId;

  bool get _isBotTurn => _vsBot && _activePlayer == 1;
  int get _currentShotIdx => _shotsTaken[_activePlayer];

  @override
  void initState() {
    super.initState();
    _initFromConfig();
    _ticker = createTicker(_onTick)..start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
    widget.cache.markGameOpened(GameId.basketball);
  }

  void _initFromConfig() {
    final cfg = _resolveArenaConfig(
      meta: GameCatalog.byId(GameId.basketball),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatch();
  }

  void _resetMatch() {
    _botTimer?.cancel();
    _nextTurnTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'basketball_${DateTime.now().millisecondsSinceEpoch}';
    _scores = List<int>.filled(_playerCount, 0);
    _shotsTaken = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _animTime = 0.0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _prepareShot();
  }

  void _prepareShot() {
    _ballPos = _BasketballEngine.startPos;
    _ballVel = Offset.zero;
    _ballRotation = 0.0;
    _flightTime = 0.0;
    _isFlying = false;
    _touchedRimOrBoard = false;
    _scoredThisShot = false;
    _isDragging = false;
    _ballTrail.clear();
    final shotNum = _currentShotIdx + 1;
    final movingTag = shotNum >= 4 ? ' · Moving Hoop!' : '';
    _statusText =
        'Shot $shotNum/${_BasketballEngine.shotsPerPlayer}$movingTag';
    _scheduleBotIfNeeded();
  }

  void _scheduleBotIfNeeded() {
    _botTimer?.cancel();
    if (_isFinished || !_isBotTurn || _isFlying) return;
    _botTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _isFinished || !_isBotTurn || _isFlying) return;
      final vel = _BasketballEngine.chooseBotShot(
        rng: _rng,
        difficulty: _difficulty,
        shotIndex: _currentShotIdx,
        animTime: _animTime,
      );
      _launchShot(vel);
    });
  }

  void _launchShot(Offset velocity) {
    _ballVel = velocity;
    _flightTime = 0.0;
    _isFlying = true;
    _isDragging = false;
    _touchedRimOrBoard = false;
    _scoredThisShot = false;
    _ballTrail.clear();
    _moveCount++;
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.033);
    if (dt <= 0) return;

    _animTime += dt;
    if (_netSway > 0) _netSway = math.max(0.0, _netSway - dt * 2.2);

    for (final p in _particles) {
      p.step(dt, gravity: 1.4);
    }
    _particles.removeWhere((p) => !p.alive);
    for (final pop in _popups) {
      pop.step(dt);
    }
    _popups.removeWhere((p) => !p.alive);

    if (_isFlying && !_isFinished) {
      _stepBallPhysics(dt);
    }

    if (mounted) setState(() {});
  }

  void _stepBallPhysics(double dt) {
    _flightTime += dt;
    final hoop = _BasketballEngine.hoopCenterForShot(_currentShotIdx, _animTime);
    final leftRim = Offset(hoop.dx - _BasketballEngine.rimHalfW, hoop.dy);
    final rightRim = Offset(hoop.dx + _BasketballEngine.rimHalfW, hoop.dy);
    final backboardX = hoop.dx + _BasketballEngine.rimHalfW + 0.032;
    final backboardTop = hoop.dy - 0.16;
    final backboardBottom = hoop.dy + 0.05;

    const subSteps = 8;
    final sdt = dt / subSteps;

    var x = _ballPos.dx;
    var y = _ballPos.dy;
    var vx = _ballVel.dx;
    var vy = _ballVel.dy;

    for (int s = 0; s < subSteps; s++) {
      final prevY = y;
      vy += _BasketballEngine.gravity * sdt;
      x += vx * sdt;
      y += vy * sdt;
      _ballRotation += vx * 8.0 * sdt;

      // Backboard collision
      if (y >= backboardTop - _BasketballEngine.ballR &&
          y <= backboardBottom + _BasketballEngine.ballR) {
        if ((x - backboardX).abs() < _BasketballEngine.ballR && vx > 0) {
          x = backboardX - _BasketballEngine.ballR;
          vx = -vx * 0.72;
          vy *= 0.88;
          _touchedRimOrBoard = true;
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        }
      }

      // Rim pins collisions
      for (final pin in <Offset>[leftRim, rightRim]) {
        final dx = x - pin.dx;
        final dy = y - pin.dy;
        const minR = _BasketballEngine.ballR + _BasketballEngine.rimPinR;
        final distSq = dx * dx + dy * dy;
        if (distSq < minR * minR && distSq > 1e-10) {
          final dist = math.sqrt(distSq);
          final nx = dx / dist;
          final ny = dy / dist;
          x = pin.dx + nx * minR;
          y = pin.dy + ny * minR;
          final dot = vx * nx + vy * ny;
          if (dot < 0) {
            vx -= 1.62 * dot * nx;
            vy -= 1.62 * dot * ny;
            _touchedRimOrBoard = true;
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
          }
        }
      }

      // Hoop scoring plane (falling downward through rim opening)
      if (!_scoredThisShot &&
          vy > 0 &&
          prevY <= hoop.dy &&
          y >= hoop.dy &&
          x > leftRim.dx + _BasketballEngine.ballR * 0.18 &&
          x < rightRim.dx - _BasketballEngine.ballR * 0.18) {
        _scoredThisShot = true;
        final pts = _touchedRimOrBoard ? 2 : 3;
        _scores[_activePlayer] += pts;
        _netSway = 1.0;
        vx *= 0.35; // Net slows ball smoothly
        vy *= 0.65;

        final color = pts == 3 ? ArcadeColors.amber : ArcadeColors.emerald;
        _popups.add(_ArenaPopup(
          x: hoop.dx,
          y: hoop.dy - 0.08,
          text: pts == 3 ? 'SWISH! +3' : 'BUCKET! +2',
          color: color,
        ));
        for (int i = 0; i < (pts == 3 ? 22 : 12); i++) {
          final a = _rng.nextDouble() * math.pi * 2;
          final spd = 0.18 + _rng.nextDouble() * 0.45;
          _particles.add(_ArenaParticle(
            x: hoop.dx,
            y: hoop.dy,
            vx: math.cos(a) * spd,
            vy: math.sin(a) * spd - 0.2,
            radius: 0.008,
            color: color,
            maxLife: 0.55,
          ));
        }
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      }
    }

    _ballPos = Offset(x, y);
    _ballVel = Offset(vx, vy);
    _ballTrail.add(_ballPos);
    if (_ballTrail.length > 14) _ballTrail.removeAt(0);

    // End of shot check
    if (y > _BasketballEngine.floorY - _BasketballEngine.ballR ||
        x > _BasketballEngine.worldW + 0.15 ||
        x < -0.15 ||
        _flightTime > 4.5) {
      _isFlying = false;
      if (!_scoredThisShot) {
        _popups.add(_ArenaPopup(
          x: x.clamp(0.15, 0.85),
          y: 0.90,
          text: 'MISS',
          color: ArcadeColors.textSecondary,
          maxLife: 0.7,
        ));
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      _shotsTaken[_activePlayer]++;
      _advanceTurnOrFinish();
    }
  }

  void _advanceTurnOrFinish() {
    if (_shotsTaken.every((s) => s >= _BasketballEngine.shotsPerPlayer)) {
      _finishMatch();
      return;
    }
    _activePlayer = (_activePlayer + 1) % _playerCount;
    _nextTurnTimer?.cancel();
    _nextTurnTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _isFinished) return;
      setState(_prepareShot);
    });
  }

  Future<void> _finishMatch() async {
    _isFinished = true;
    int best = _scores[0];
    int bestIdx = 0;
    int ties = 1;
    for (int i = 1; i < _playerCount; i++) {
      if (_scores[i] > best) {
        best = _scores[i];
        bestIdx = i;
        ties = 1;
      } else if (_scores[i] == best) {
        ties++;
      }
    }
    _winnerIndex = ties > 1 ? null : bestIdx;
    final names = _buildDisplayNames(
      playerCount: _playerCount,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    _victorySummary = _winnerIndex == null
        ? 'Tie game on the hardwood at $best pts!'
        : '${names[_winnerIndex!]} wins the shootout with $best pts!';
    _showVictoryOverlay = true;
    ArcadeAudioService.instance.playSfx(
      _winnerIndex == 0 || !_vsBot ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.basketball,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: _winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  Offset _aimVelocityFromDrag({double flickBoost = 0.0}) {
    final delta = _dragCurrent - _dragStart;
    if (delta.distance < 0.03) return Offset.zero;
    // Support both upward flicks AND downward slingshot pulls seamlessly!
    final vec = delta.dy < 0 ? delta : -delta;
    if (vec.dy >= -0.02) return Offset.zero;
    final ratio = (vec.distance / 0.34).clamp(0.25, 1.0);
    final spd = (1.15 + ratio * 1.48 + flickBoost * 0.25).clamp(1.05, 2.72);
    final ang = math.atan2(vec.dy, vec.dx);
    return Offset(math.cos(ang) * spd, math.sin(ang) * spd);
  }

  List<Offset> _previewArc(Offset v0) {
    if (v0 == Offset.zero) return const <Offset>[];
    final pts = <Offset>[];
    for (int i = 1; i <= 11; i++) {
      final t = i * 0.042;
      final px = _BasketballEngine.startPos.dx + v0.dx * t;
      final py = _BasketballEngine.startPos.dy +
          v0.dy * t +
          0.5 * _BasketballEngine.gravity * t * t;
      if (py > _BasketballEngine.floorY) break;
      pts.add(Offset(px, py));
    }
    return pts;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _nextTurnTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.basketball);
    final names = _buildDisplayNames(
      playerCount: _playerCount,
      vsBot: _vsBot,
      names: _playerNames,
      difficulty: _difficulty,
    );
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final canShoot = !_isFinished && !_isFlying && !_isBotTurn;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      playerNames: names,
      scoreUnit: 'pts',
      vsBot: _vsBot,
      difficulty: _difficulty,
      statusBanner: _statusText,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(_resetMatch),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        if (_vsBot) _playerCount = 2;
        _resetMatch();
      }),
      onChangePlayerCount: (count) => setState(() {
        _playerCount = count;
        _resetMatch();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      extraControl: ArcadeIconPill(
        icon: Icons.sports_basketball_rounded,
        onTap: null,
        badgeText:
            'Shot ${(_currentShotIdx + 1).clamp(1, _BasketballEngine.shotsPerPlayer)}/${_BasketballEngine.shotsPerPlayer}',
        color: ArcadeColors.amber,
      ),
      board: Center(
        child: AspectRatio(
          aspectRatio: _BasketballEngine.worldW / _BasketballEngine.worldH,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = constraints.maxWidth / _BasketballEngine.worldW;
              final previewVel =
                  _isDragging ? _aimVelocityFromDrag() : Offset.zero;
              final previewPts = _previewArc(previewVel);
              final hoop =
                  _BasketballEngine.hoopCenterForShot(_currentShotIdx, _animTime);

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: canShoot
                    ? (d) {
                        final p = Offset(
                          d.localPosition.dx / scale,
                          d.localPosition.dy / scale,
                        );
                        setState(() {
                          _isDragging = true;
                          _dragStart = p;
                          _dragCurrent = p;
                        });
                      }
                    : null,
                onPanUpdate: _isDragging
                    ? (d) {
                        final p = Offset(
                          d.localPosition.dx / scale,
                          d.localPosition.dy / scale,
                        );
                        setState(() => _dragCurrent = p);
                      }
                    : null,
                onPanEnd: _isDragging
                    ? (details) {
                        final flickSpd =
                            (details.velocity.pixelsPerSecond.distance /
                                    (constraints.maxHeight * 1.4))
                                .clamp(0.0, 1.0);
                        final v = _aimVelocityFromDrag(flickBoost: flickSpd);
                        setState(() => _isDragging = false);
                        if (v != Offset.zero) {
                          _launchShot(v);
                        }
                      }
                    : null,
                onPanCancel: _isDragging
                    ? () => setState(() => _isDragging = false)
                    : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.45),
                      width: 1.8,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _BasketballPainter(
                        hoop: hoop,
                        ballPos: _ballPos,
                        ballRotation: _ballRotation,
                        ballTrail: _ballTrail,
                        previewPoints: previewPts,
                        netSway: _netSway,
                        activeColor: activeColor,
                        isMovingHoop: _currentShotIdx >= 3,
                        particles: _particles,
                        popups: _popups,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BasketballPainter extends CustomPainter {
  _BasketballPainter({
    required this.hoop,
    required this.ballPos,
    required this.ballRotation,
    required this.ballTrail,
    required this.previewPoints,
    required this.netSway,
    required this.activeColor,
    required this.isMovingHoop,
    required this.particles,
    required this.popups,
  });

  final Offset hoop;
  final Offset ballPos;
  final double ballRotation;
  final List<Offset> ballTrail;
  final List<Offset> previewPoints;
  final double netSway;
  final Color activeColor;
  final bool isMovingHoop;
  final List<_ArenaParticle> particles;
  final List<_ArenaPopup> popups;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _BasketballEngine.worldW;
    final floorY = _BasketballEngine.floorY * s;

    // Arena backdrop
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0A0F1D),
    );

    // Subtle stadium spotlight gradient
    final spot = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.35, -0.35),
        radius: 0.9,
        colors: <Color>[
          ArcadeColors.amber.withValues(alpha: 0.12),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, spot);

    // Court floor
    canvas.drawRect(
      Rect.fromLTRB(0, floorY, size.width, size.height),
      Paint()..color = const Color(0xFF1A1E2E),
    );
    canvas.drawLine(
      Offset(0, floorY),
      Offset(size.width, floorY),
      Paint()
        ..color = ArcadeColors.amber.withValues(alpha: 0.55)
        ..strokeWidth = 2.4,
    );

    // Stanchion pole & Backboard
    final rimLeft = Offset((hoop.dx - _BasketballEngine.rimHalfW) * s, hoop.dy * s);
    final rimRight = Offset((hoop.dx + _BasketballEngine.rimHalfW) * s, hoop.dy * s);
    final boardX = (hoop.dx + _BasketballEngine.rimHalfW + 0.032) * s;
    final boardTop = (hoop.dy - 0.16) * s;
    final boardBottom = (hoop.dy + 0.05) * s;

    // Support pole
    canvas.drawLine(
      Offset(boardX + 0.04 * s, (boardTop + boardBottom) * 0.5),
      Offset(boardX + 0.04 * s, floorY),
      Paint()
        ..color = const Color(0xFF2B354D)
        ..strokeWidth = 6,
    );
    canvas.drawLine(
      Offset(boardX, (boardTop + boardBottom) * 0.5),
      Offset(boardX + 0.04 * s, (boardTop + boardBottom) * 0.5),
      Paint()
        ..color = const Color(0xFF3E4B6B)
        ..strokeWidth = 5,
    );

    if (isMovingHoop) {
      canvas.drawCircle(
        Offset(boardX + 0.04 * s, (boardTop + boardBottom) * 0.5),
        6,
        Paint()..color = ArcadeColors.cyan,
      );
    }

    // Backboard
    canvas.drawLine(
      Offset(boardX, boardTop),
      Offset(boardX, boardBottom),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(boardX - 2, hoop.dy * s - 0.045 * s),
      Offset(boardX - 2, hoop.dy * s + 0.008 * s),
      Paint()
        ..color = ArcadeColors.coral
        ..strokeWidth = 3,
    );

    // Bracket from board to right rim
    canvas.drawLine(
      rimRight,
      Offset(boardX, hoop.dy * s),
      Paint()
        ..color = ArcadeColors.coral
        ..strokeWidth = 3.5,
    );

    // Back half of net
    _drawNet(canvas, rimLeft, rimRight, s);

    // Aim trajectory preview
    for (int i = 0; i < previewPoints.length; i++) {
      final alpha = (1.0 - i / (previewPoints.length + 1)) * 0.88;
      canvas.drawCircle(
        Offset(previewPoints[i].dx * s, previewPoints[i].dy * s),
        3.2,
        Paint()..color = activeColor.withValues(alpha: alpha),
      );
    }

    // Ball trail
    for (int i = 0; i < ballTrail.length; i++) {
      final t = (i + 1) / ballTrail.length;
      canvas.drawCircle(
        Offset(ballTrail[i].dx * s, ballTrail[i].dy * s),
        _BasketballEngine.ballR * s * (0.28 + 0.58 * t),
        Paint()..color = ArcadeColors.amber.withValues(alpha: t * 0.28),
      );
    }

    // Basketball
    final bp = Offset(ballPos.dx * s, ballPos.dy * s);
    final br = _BasketballEngine.ballR * s;
    canvas.drawCircle(
      bp,
      br * 1.25,
      Paint()..color = ArcadeColors.amber.withValues(alpha: 0.22),
    );
    canvas.drawCircle(bp, br, Paint()..color = const Color(0xFFFF7A1A));
    canvas.save();
    canvas.translate(bp.dx, bp.dy);
    canvas.rotate(ballRotation);
    final seamPaint = Paint()
      ..color = const Color(0xFF3E1904)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(-br, 0), Offset(br, 0), seamPaint);
    canvas.drawLine(Offset(0, -br), Offset(0, br), seamPaint);
    canvas.drawCircle(Offset.zero, br, seamPaint);
    canvas.restore();

    // Front rim drawn over ball for realistic 2.5D pass-through
    canvas.drawLine(
      rimLeft,
      rimRight,
      Paint()
        ..color = ArcadeColors.coral
        ..strokeWidth = 4.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(rimLeft, 3.5, Paint()..color = Colors.white);
    canvas.drawCircle(rimRight, 3.5, Paint()..color = Colors.white);

    _paintNormalizedParticles(canvas, s, particles, popups);
  }

  void _drawNet(Canvas canvas, Offset rimLeft, Offset rimRight, double s) {
    final netHeight = 0.095 * s;
    final swayOffset = math.sin(netSway * math.pi * 3) * netSway * 10.0;
    final botLeft = Offset(rimLeft.dx + 0.022 * s + swayOffset, rimLeft.dy + netHeight);
    final botRight = Offset(rimRight.dx - 0.022 * s + swayOffset, rimRight.dy + netHeight);
    final netPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1.4;

    const strands = 4;
    for (int i = 0; i <= strands; i++) {
      final t = i / strands;
      final topPt = Offset.lerp(rimLeft, rimRight, t)!;
      final botPt = Offset.lerp(botLeft, botRight, t)!;
      canvas.drawLine(topPt, botPt, netPaint);
    }
    canvas.drawLine(
      Offset.lerp(rimLeft, botLeft, 0.45)!,
      Offset.lerp(rimRight, botRight, 0.45)!,
      netPaint,
    );
    canvas.drawLine(botLeft, botRight, netPaint);
  }

  @override
  bool shouldRepaint(covariant _BasketballPainter oldDelegate) => true;
}
