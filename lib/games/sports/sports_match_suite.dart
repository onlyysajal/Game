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
import '../../core/widgets/privacy_curtain.dart';

// ---------------------------------------------------------------------------
// Shared Match Setup & 2D Physics Helpers
// ---------------------------------------------------------------------------

class _ResolvedMatchConfig {
  const _ResolvedMatchConfig({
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

_ResolvedMatchConfig _resolveMatchConfig({
  required GameMeta meta,
  required AppCacheController cache,
  CachedGameState? snapshot,
  GameLaunchConfig? launchConfig,
}) {
  final defaultCount = meta.minPlayers.clamp(2, meta.maxPlayers);
  if (launchConfig != null) {
    return _ResolvedMatchConfig(
      vsBot: meta.supportsBot && launchConfig.vsBot,
      playerCount:
          launchConfig.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames: launchConfig.playerNames,
      difficulty: launchConfig.difficulty,
    );
  }
  if (snapshot != null && !snapshot.isFinished) {
    return _ResolvedMatchConfig(
      vsBot: meta.supportsBot && snapshot.vsBot,
      playerCount:
          snapshot.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames: snapshot.playerNames.isNotEmpty
          ? snapshot.playerNames
          : cache.playerNames,
      difficulty: snapshot.difficulty,
    );
  }
  return _ResolvedMatchConfig(
    vsBot: meta.supportsBot && (snapshot?.vsBot ?? false),
    playerCount: defaultCount,
    playerNames: cache.playerNames,
    difficulty: cache.difficultyFor(meta.id),
  );
}

String _playerDisplayName(
  int index, {
  required bool vsBot,
  required int playerCount,
  required List<String> names,
  required BotDifficulty difficulty,
}) {
  if (vsBot && index > 0) {
    return playerCount <= 2 ? 'Bot (${difficulty.label})' : 'Bot $index';
  }
  if (index >= 0 && index < names.length && names[index].trim().isNotEmpty) {
    return names[index].trim();
  }
  return 'Player ${index + 1}';
}

double _gaussianNoise(math.Random rng, double sigma) {
  final u1 = math.max(1e-6, rng.nextDouble());
  final u2 = rng.nextDouble();
  return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2) * sigma;
}

double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

class _DiscBody {
  _DiscBody({
    required this.x,
    required this.y,
    required this.radius,
    required this.mass,
    this.vx = 0.0,
    this.vy = 0.0,
  });

  double x;
  double y;
  final double radius;
  final double mass;
  double vx;
  double vy;
}

/// Resolves an elastic 2D collision between two discs if overlapping.
/// Returns the relative normal impact speed (> 0 if collision occurred).
double _resolveDiscCollision(
  _DiscBody a,
  _DiscBody b, {
  double restitution = 0.94,
}) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final minDist = a.radius + b.radius;
  final distSq = dx * dx + dy * dy;
  if (distSq >= minDist * minDist || distSq < 1e-12) return 0.0;

  final dist = math.sqrt(distSq);
  final nx = dx / dist;
  final ny = dy / dist;

  // Separate overlap proportional to inverse masses
  final invMassA = 1.0 / a.mass;
  final invMassB = 1.0 / b.mass;
  final invSum = invMassA + invMassB;
  final overlap = (minDist - dist) + 1e-5;
  a.x -= nx * overlap * (invMassA / invSum);
  a.y -= ny * overlap * (invMassA / invSum);
  b.x += nx * overlap * (invMassB / invSum);
  b.y += ny * overlap * (invMassB / invSum);

  // Relative velocity along normal
  final rvx = b.vx - a.vx;
  final rvy = b.vy - a.vy;
  final velAlongNormal = rvx * nx + rvy * ny;
  if (velAlongNormal > 0) return 0.0;

  final j = -(1.0 + restitution) * velAlongNormal / invSum;
  final impX = j * nx;
  final impY = j * ny;

  a.vx -= impX * invMassA;
  a.vy -= impY * invMassA;
  b.vx += impX * invMassB;
  b.vy += impY * invMassB;

  return -velAlongNormal;
}

/// Checks whether the segment from (ax, ay) to (bx, by) intersects a disc of
/// inflated radius `clearance` centered at (cx, cy).
bool _segmentHitsDisc(
  double ax,
  double ay,
  double bx,
  double by,
  double cx,
  double cy,
  double clearance,
) {
  final abx = bx - ax;
  final aby = by - ay;
  final lenSq = abx * abx + aby * aby;
  if (lenSq < 1e-9) return false;
  final t = (((cx - ax) * abx + (cy - ay) * aby) / lenSq).clamp(0.0, 1.0);
  if (t <= 0.03 || t >= 0.97) return false;
  final px = ax + abx * t;
  final py = ay + aby * t;
  final dx = cx - px;
  final dy = cy - py;
  return dx * dx + dy * dy < clearance * clearance;
}

// ===========================================================================
// 1. PENALTY SHOOTOUT (GameId.penaltyShootout)
// ===========================================================================

enum _PenaltyZone {
  topLeft('TOP L', -0.74, -0.68),
  bottomLeft('LOW L', -0.72, 0.62),
  center('CENTER', 0.0, 0.08),
  topRight('TOP R', 0.74, -0.68),
  bottomRight('LOW R', 0.72, 0.62);

  const _PenaltyZone(this.label, this.gx, this.gy);
  final String label;
  // Normalized within goal mouth: x in [-1, 1], y in [-1 (crossbar), 1 (turf)]
  final double gx;
  final double gy;

  int get sideBucket {
    switch (this) {
      case _PenaltyZone.topLeft:
      case _PenaltyZone.bottomLeft:
        return -1;
      case _PenaltyZone.center:
        return 0;
      case _PenaltyZone.topRight:
      case _PenaltyZone.bottomRight:
        return 1;
    }
  }

  bool get isTop =>
      this == _PenaltyZone.topLeft || this == _PenaltyZone.topRight;
}

enum _KeeperDive {
  left('DIVE LEFT', -1, -0.60),
  center('STAY CENTER', 0, 0.0),
  right('DIVE RIGHT', 1, 0.60);

  const _KeeperDive(this.label, this.side, this.targetGx);
  final String label;
  final int side;
  final double targetGx;
}

enum _PenaltyPhase {
  keeperCurtain,
  keeperPick,
  shooterCurtain,
  shooterAim,
  flying,
  postKick,
}

enum _KickOutcome { pending, goal, saved, woodwork }

class _PenaltyShotPlan {
  const _PenaltyShotPlan({
    required this.zone,
    required this.power,
    required this.curve,
  });

  final _PenaltyZone zone;
  final double power; // 0.35 .. 1.0
  final double curve; // -1.0 .. +1.0
}

class _PenaltyBotAI {
  static _KeeperDive chooseKeeperDive({
    required BotDifficulty difficulty,
    required List<_PenaltyZone> humanShootHistory,
    required math.Random rng,
  }) {
    if (difficulty == BotDifficulty.easy) {
      return _KeeperDive.values[rng.nextInt(3)];
    }

    // Track human shooter left / center / right frequencies
    final counts = <int, double>{-1: 1.0, 0: 0.7, 1: 1.0};
    for (int i = 0; i < humanShootHistory.length; i++) {
      final weight = difficulty == BotDifficulty.superHard
          ? (1.0 + i * 0.45) // Strongly weight recent pattern
          : 1.0;
      final side = humanShootHistory[i].sideBucket;
      counts[side] = (counts[side] ?? 0) + weight;
    }

    if (difficulty == BotDifficulty.superHard && humanShootHistory.length >= 2) {
      final last = humanShootHistory[humanShootHistory.length - 1].sideBucket;
      final prev = humanShootHistory[humanShootHistory.length - 2].sideBucket;
      // Detect alternation pattern (e.g. L -> R -> L) or streak pattern (L -> L -> L)
      if (last == prev) {
        counts[last] = (counts[last] ?? 0) + 1.4;
      } else if (last != 0 && prev != 0) {
        // Likely switches back to prev side
        counts[prev] = (counts[prev] ?? 0) + 1.8;
      }
      // Pick highest probability dive with slight unpredictability
      final sorted = counts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final topSide = rng.nextDouble() < 0.80 ? sorted.first.key : sorted[1].key;
      return _KeeperDive.values.firstWhere((d) => d.side == topSide);
    }

    // Hard: weighted roulette over history
    final total = counts.values.reduce((a, b) => a + b);
    var roll = rng.nextDouble() * total;
    for (final e in counts.entries) {
      roll -= e.value;
      if (roll <= 0) {
        return _KeeperDive.values.firstWhere((d) => d.side == e.key);
      }
    }
    return _KeeperDive.center;
  }

  static _PenaltyShotPlan chooseShot({
    required BotDifficulty difficulty,
    required List<_KeeperDive> humanDiveHistory,
    required math.Random rng,
  }) {
    if (difficulty == BotDifficulty.easy) {
      const easyZones = <_PenaltyZone>[
        _PenaltyZone.bottomLeft,
        _PenaltyZone.center,
        _PenaltyZone.bottomRight,
        _PenaltyZone.topLeft,
      ];
      return _PenaltyShotPlan(
        zone: easyZones[rng.nextInt(easyZones.length)],
        power: 0.52 + rng.nextDouble() * 0.25,
        curve: (rng.nextDouble() - 0.5) * 0.4,
      );
    }

    if (difficulty == BotDifficulty.hard) {
      final zone = _PenaltyZone.values[rng.nextInt(_PenaltyZone.values.length)];
      return _PenaltyShotPlan(
        zone: zone,
        power: 0.72 + rng.nextDouble() * 0.16,
        curve: (zone.sideBucket == -1 ? 0.5 : zone.sideBucket == 1 ? -0.5 : 0.0) +
            (rng.nextDouble() - 0.5) * 0.3,
      );
    }

    // Super Hard: exploit human keeper's favorite dive side & place in top bins
    final diveCounts = <int, double>{-1: 0.0, 0: 0.0, 1: 0.0};
    for (int i = 0; i < humanDiveHistory.length; i++) {
      final s = humanDiveHistory[i].side;
      diveCounts[s] = (diveCounts[s] ?? 0) + (1.0 + i * 0.35);
    }
    int leastDivedSide = 1;
    double minScore = double.infinity;
    final candidates = <int>[-1, 1, 0]..shuffle(rng);
    for (final side in candidates) {
      final val = diveCounts[side] ?? 0.0;
      if (val < minScore) {
        minScore = val;
        leastDivedSide = side;
      }
    }

    final _PenaltyZone chosenZone;
    if (leastDivedSide == -1) {
      chosenZone = rng.nextDouble() < 0.72
          ? _PenaltyZone.topLeft
          : _PenaltyZone.bottomLeft;
    } else if (leastDivedSide == 1) {
      chosenZone = rng.nextDouble() < 0.72
          ? _PenaltyZone.topRight
          : _PenaltyZone.bottomRight;
    } else {
      chosenZone = _PenaltyZone.center;
    }

    final idealCurve = chosenZone.sideBucket == -1
        ? -0.65
        : chosenZone.sideBucket == 1
            ? 0.65
            : 0.2;
    return _PenaltyShotPlan(
      zone: chosenZone,
      power: 0.80 + rng.nextDouble() * 0.10,
      curve: idealCurve,
    );
  }
}

class PenaltyShootoutScreen extends StatefulWidget {
  const PenaltyShootoutScreen({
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
  State<PenaltyShootoutScreen> createState() => _PenaltyShootoutScreenState();
}

class _PenaltyShootoutScreenState extends State<PenaltyShootoutScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final AnimationController _flightController;
  late final Ticker _powerTicker;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late String _sessionId;
  List<int> _scores = <int>[0, 0];
  final List<List<_KickOutcome>> _kickHistory = <List<_KickOutcome>>[
    <_KickOutcome>[],
    <_KickOutcome>[],
  ];
  final List<_PenaltyZone> _humanShootHistory = <_PenaltyZone>[];
  final List<_KeeperDive> _humanDiveHistory = <_KeeperDive>[];

  int _round = 1; // 1..5, then 6+ sudden death
  int _turnInRound = 0; // 0 = P0 shoots / P1 keeps; 1 = P1 shoots / P0 keeps
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';

  _PenaltyPhase _phase = _PenaltyPhase.shooterAim;
  _PenaltyZone _selectedZone = _PenaltyZone.topRight;
  _KeeperDive _lockedDive = _KeeperDive.center;
  double _curve = 0.0; // -1.0 .. 1.0
  double _powerValue = 0.65; // oscillating 0.25..1.0
  double _powerPhase = 0.0;
  double _lockedPower = 0.72;
  _KickOutcome _lastOutcome = _KickOutcome.pending;
  String _outcomeText = '';
  double _netRipple = 0.0;
  double _targetGx = 0.74;
  double _targetGy = -0.68;

  Timer? _clockTimer;
  Timer? _stepTimer;
  Duration _lastTick = Duration.zero;

  int get _shooterIndex => _turnInRound;
  int get _keeperIndex => 1 - _turnInRound;

  @override
  void initState() {
    super.initState();
    _flightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )
      ..addListener(() {
        if (mounted) setState(() {});
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _resolveKickImpact();
        }
      });

    _powerTicker = createTicker(_onPowerTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.penaltyShootout);
  }

  void _initFromConfig() {
    final cfg = _resolveMatchConfig(
      meta: GameCatalog.byId(GameId.penaltyShootout),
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
    _stepTimer?.cancel();
    _flightController.reset();
    _difficulty = _nextDifficulty;
    _sessionId = 'penalty_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _kickHistory[0].clear();
    _kickHistory[1].clear();
    _humanShootHistory.clear();
    _humanDiveHistory.clear();
    _round = 1;
    _turnInRound = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _selectedZone = _PenaltyZone.topRight;
    _lockedDive = _KeeperDive.center;
    _curve = 0.0;
    _powerPhase = 0.0;
    _powerValue = 0.65;
    _lastOutcome = _KickOutcome.pending;
    _outcomeText = '';
    _netRipple = 0.0;
    _prepareTurnPhase();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _onPowerTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_isFinished) return;

    bool dirty = false;
    if (_netRipple > 0.001) {
      _netRipple = math.max(0.0, _netRipple - dt * 1.9);
      dirty = true;
    }

    if (_phase == _PenaltyPhase.shooterAim) {
      final speed = switch (_difficulty) {
        BotDifficulty.easy => 2.3,
        BotDifficulty.hard => 2.9,
        BotDifficulty.superHard => 3.4,
      };
      _powerPhase += dt * speed;
      _powerValue = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(_powerPhase));
      dirty = true;
    }

    if (dirty && mounted) setState(() {});
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _stepTimer?.cancel();
    _powerTicker.dispose();
    _flightController.dispose();
    super.dispose();
  }

  void _prepareTurnPhase() {
    _stepTimer?.cancel();
    _flightController.reset();
    _lastOutcome = _KickOutcome.pending;
    _outcomeText = '';

    if (_vsBot) {
      if (_shooterIndex == 0) {
        // Human shoots vs Bot keeper
        _phase = _PenaltyPhase.shooterAim;
      } else {
        // Bot shoots vs Human keeper -> Human picks dive directly!
        _phase = _PenaltyPhase.keeperPick;
      }
    } else {
      // Pass & Play: Keeper always locks dive privately first
      _phase = _PenaltyPhase.keeperCurtain;
    }
  }

  void _selectKeeperDive(_KeeperDive dive) {
    if (_isFinished || _phase != _PenaltyPhase.keeperPick) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    _lockedDive = dive;

    if (_vsBot) {
      // Human was keeping against Bot shooter
      _humanDiveHistory.add(dive);
      final plan = _PenaltyBotAI.chooseShot(
        difficulty: _difficulty,
        humanDiveHistory: _humanDiveHistory,
        rng: _rng,
      );
      _selectedZone = plan.zone;
      _lockedPower = plan.power;
      _curve = plan.curve;
      _launchBall();
    } else {
      setState(() {
        _phase = _PenaltyPhase.shooterCurtain;
      });
    }
  }

  void _shootBall() {
    if (_isFinished || _phase != _PenaltyPhase.shooterAim) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    _lockedPower = _powerValue;

    if (_vsBot) {
      _humanShootHistory.add(_selectedZone);
      _lockedDive = _PenaltyBotAI.chooseKeeperDive(
        difficulty: _difficulty,
        humanShootHistory: _humanShootHistory,
        rng: _rng,
      );
    }
    _launchBall();
  }

  void _launchBall() {
    // Check overpower scatter/woodwork risk if power > 0.92
    double gx = _selectedZone.gx;
    double gy = _selectedZone.gy;
    if (_lockedPower > 0.92) {
      final excess = (_lockedPower - 0.92) / 0.08; // 0..1
      if (_rng.nextDouble() < 0.25 + excess * 0.45) {
        // Sail into crossbar or off post!
        gy = -1.04 - _rng.nextDouble() * 0.14;
        gx = _selectedZone.gx * (1.03 + _rng.nextDouble() * 0.10);
      }
    } else {
      // Small natural placement spread scaled inversely by sweet-spot accuracy
      final spread = (1.0 - _lockedPower) * 0.08;
      gx += (_rng.nextDouble() - 0.5) * spread;
      gy += (_rng.nextDouble() - 0.5) * spread;
    }

    setState(() {
      _targetGx = gx.clamp(-1.18, 1.18);
      _targetGy = gy.clamp(-1.22, 0.85);
      _phase = _PenaltyPhase.flying;
    });
    _flightController.forward(from: 0.0);
  }

  void _resolveKickImpact() {
    if (!mounted || _isFinished) return;
    final bool isWoodwork = _targetGy < -0.96 || _targetGx.abs() > 0.98;
    _KickOutcome outcome;

    if (isWoodwork) {
      outcome = _KickOutcome.woodwork;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      _outcomeText = _targetGy < -0.96 ? 'OFF THE CROSSBAR!' : 'WIDE OF THE POST!';
    } else {
      // Keeper reach check
      final keeperReach = _vsBot && _keeperIndex == 1
          ? switch (_difficulty) {
              BotDifficulty.easy => 0.34,
              BotDifficulty.hard => 0.44,
              BotDifficulty.superHard => 0.52,
            }
          : 0.43;

      final sameSide = _lockedDive.side == _selectedZone.sideBucket;
      final diveX = _lockedDive.targetGx;
      final dx = (_targetGx - diveX).abs();
      final isTop = _selectedZone.isTop;

      bool saved = false;
      if (sameSide) {
        if (!isTop) {
          // Low corners or center are saved when keeper picks the right side,
          // unless power + curve beat the reach
          final beatProbability =
              ((_lockedPower - 0.72) * 0.55 + _curve.abs() * 0.14)
                  .clamp(0.0, 0.35);
          saved = _rng.nextDouble() > beatProbability;
        } else {
          // Top bins require strong dive reach & can beat keeper at high power
          final saveChance =
              (keeperReach + 0.18 - (_lockedPower - 0.60) * 0.45).clamp(0.22, 0.72);
          saved = dx < 0.36 && _rng.nextDouble() < saveChance;
        }
      } else if (_lockedDive == _KeeperDive.center && _targetGx.abs() < 0.28) {
        saved = true;
      }

      if (saved) {
        outcome = _KickOutcome.saved;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
        _outcomeText = 'GREAT SAVE!';
      } else {
        outcome = _KickOutcome.goal;
        _scores[_shooterIndex]++;
        _netRipple = 1.0;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        _outcomeText = _selectedZone.isTop ? 'TOP BIN GOAL!' : 'GOAL!';
      }
    }

    setState(() {
      _lastOutcome = outcome;
      _kickHistory[_shooterIndex].add(outcome);
      _moveCount++;
      _phase = _PenaltyPhase.postKick;
    });

    _stepTimer = Timer(const Duration(milliseconds: 1150), () {
      if (!mounted) return;
      _advanceAfterKick();
    });
  }

  void _advanceAfterKick() {
    // Check clinch during regular 5 rounds or sudden death after equal kicks
    final k0 = _kickHistory[0].length;
    final k1 = _kickHistory[1].length;
    const maxRegular = 5;

    if (_round <= maxRegular) {
      final rem0 = maxRegular - k0;
      final rem1 = maxRegular - k1;
      if (_scores[0] - _scores[1] > rem1) {
        _finishMatch(0);
        return;
      }
      if (_scores[1] - _scores[0] > rem0) {
        _finishMatch(1);
        return;
      }
    } else if (k0 == k1 && _scores[0] != _scores[1]) {
      _finishMatch(_scores[0] > _scores[1] ? 0 : 1);
      return;
    }

    setState(() {
      if (_turnInRound == 0) {
        _turnInRound = 1;
      } else {
        _turnInRound = 0;
        _round++;
      }
      _prepareTurnPhase();
    });
  }

  Future<void> _finishMatch(int winner) async {
    _stepTimer?.cancel();
    _isFinished = true;
    _winnerIndex = winner;
    final winnerName = _playerDisplayName(
      winner,
      vsBot: _vsBot,
      playerCount: 2,
      names: _playerNames,
      difficulty: _difficulty,
    );
    _victorySummary =
        '$winnerName wins the shootout ${_scores[0]}–${_scores[1]}'
        '${_round > 5 ? ' in Sudden Death!' : '!'}';

    if (winner == 0) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.win);
    } else {
      ArcadeAudioService.instance.playSfx(_vsBot ? ArcadeSfx.lose : ArcadeSfx.win);
    }

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.penaltyShootout,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );

    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  String _shooterName(int idx) => _playerDisplayName(
        idx,
        vsBot: _vsBot,
        playerCount: 2,
        names: _playerNames,
        difficulty: _difficulty,
      );

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.penaltyShootout);
    final roundLabel = _round <= 5 ? 'Round $_round / 5' : 'Sudden Death R$_round';
    final banner = '$roundLabel · ${_shooterName(_shooterIndex)} shooting';

    return GameShell(
      meta: meta,
      activePlayer: _shooterIndex,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _nextDifficulty,
      statusBanner: banner,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () {
        setState(() {
          _vsBot = !_vsBot;
          _resetMatch();
        });
      },
      onRestart: () => setState(_resetMatch),
      onBack: () => Navigator.of(context).pop(),
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _buildBoard(),
    );
  }

  Widget _buildBoard() {
    if (_phase == _PenaltyPhase.keeperCurtain) {
      return Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: PassDeviceCurtain(
              playerName: _shooterName(_keeperIndex),
              playerColor: ArcadeColors.playerColor(_keeperIndex),
              prompt:
                  'Keeper: secretly lock your dive (Left, Center, or Right) before the shooter steps up!',
              buttonLabel: 'LOCK KEEPER DIVE',
              hapticsEnabled: widget.cache.hapticsEnabled,
              onReveal: () => setState(() => _phase = _PenaltyPhase.keeperPick),
            ),
          ),
        ),
      );
    }

    if (_phase == _PenaltyPhase.shooterCurtain) {
      return Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: PassDeviceCurtain(
              playerName: _shooterName(_shooterIndex),
              playerColor: ArcadeColors.playerColor(_shooterIndex),
              prompt: 'Keeper dive locked! Pass device to the Shooter.',
              buttonLabel: 'STEP UP TO SPOT',
              hapticsEnabled: widget.cache.hapticsEnabled,
              onReveal: () => setState(() => _phase = _PenaltyPhase.shooterAim),
            ),
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        _buildScoreboardDots(),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, pitchConstraints) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: _phase == _PenaltyPhase.shooterAim
                    ? (d) => _selectZoneFromPoint(
                        d.localPosition, pitchConstraints.biggest)
                    : null,
                child: CustomPaint(
                  size: pitchConstraints.biggest,
                  painter: _PenaltyPitchPainter(
                    phase: _phase,
                    selectedZone: _selectedZone,
                    lockedDive: _lockedDive,
                    flightProgress: _flightController.value,
                    targetGx: _targetGx,
                    targetGy: _targetGy,
                    curve: _curve,
                    netRipple: _netRipple,
                    lastOutcome: _lastOutcome,
                    outcomeText: _outcomeText,
                    shooterColor: ArcadeColors.playerColor(_shooterIndex),
                    keeperColor: ArcadeColors.playerColor(_keeperIndex),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _buildControls(),
      ],
    );
  }

  void _selectZoneFromPoint(Offset local, Size size) {
    final goalRect = _PenaltyPitchPainter.computeGoalRect(size);
    // Map tap to normalized [-1..1] inside goal
    final gx = ((local.dx - goalRect.center.dx) / (goalRect.width * 0.5))
        .clamp(-1.0, 1.0);
    final gy = ((local.dy - goalRect.center.dy) / (goalRect.height * 0.5))
        .clamp(-1.0, 1.0);

    _PenaltyZone best = _selectedZone;
    double bestDist = double.infinity;
    for (final z in _PenaltyZone.values) {
      final d = (gx - z.gx) * (gx - z.gx) + (gy - z.gy) * (gy - z.gy);
      if (d < bestDist) {
        bestDist = d;
        best = z;
      }
    }
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() => _selectedZone = best);
  }

  Widget _buildScoreboardDots() {
    final totalSlots = math.max(5, math.max(_kickHistory[0].length, _kickHistory[1].length));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(2, (p) {
          final color = ArcadeColors.playerColor(p);
          return Padding(
            padding: EdgeInsets.only(bottom: p == 0 ? 4 : 0),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 68,
                  child: Text(
                    _shooterName(p),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: List<Widget>.generate(totalSlots, (i) {
                        final outcome = i < _kickHistory[p].length
                            ? _kickHistory[p][i]
                            : _KickOutcome.pending;
                        final dotColor = switch (outcome) {
                          _KickOutcome.goal => ArcadeColors.emerald,
                          _KickOutcome.saved ||
                          _KickOutcome.woodwork =>
                            ArcadeColors.coral,
                          _KickOutcome.pending => ArcadeColors.borderSubtle,
                        };
                        return Container(
                          width: 16,
                          height: 16,
                          margin: const EdgeInsets.only(right: 5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: outcome == _KickOutcome.pending
                                ? Colors.transparent
                                : dotColor.withValues(alpha: 0.22),
                            border: Border.all(color: dotColor, width: 1.4),
                          ),
                          child: outcome == _KickOutcome.pending
                              ? null
                              : Icon(
                                  outcome == _KickOutcome.goal
                                      ? Icons.check_rounded
                                      : Icons.close_rounded,
                                  size: 11,
                                  color: dotColor,
                                ),
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildControls() {
    if (_phase == _PenaltyPhase.keeperPick) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '${_shooterName(_keeperIndex)}: CHOOSE DIVE DIRECTION',
              style: TextStyle(
                color: ArcadeColors.playerColor(_keeperIndex),
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: _KeeperDive.values.map((dive) {
                final icon = switch (dive) {
                  _KeeperDive.left => Icons.keyboard_double_arrow_left_rounded,
                  _KeeperDive.center => Icons.pan_tool_rounded,
                  _KeeperDive.right => Icons.keyboard_double_arrow_right_rounded,
                };
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                        right: dive != _KeeperDive.right ? 8 : 0),
                    child: ArcadeButton(
                      label: dive.label.split(' ').last,
                      icon: icon,
                      compact: true,
                      color: ArcadeColors.playerColor(_keeperIndex),
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: () => _selectKeeperDive(dive),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      );
    }

    if (_phase == _PenaltyPhase.shooterAim) {
      final zoneColor = _powerValue > 0.92
          ? ArcadeColors.coral
          : _powerValue > 0.68
              ? ArcadeColors.emerald
              : ArcadeColors.amber;
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: ArcadeColors.bgSurface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text(
                  'CURVE',
                  style: TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 7),
                    ),
                    child: Slider(
                      value: _curve,
                      min: -1.0,
                      max: 1.0,
                      activeColor: ArcadeColors.cyan,
                      inactiveColor: ArcadeColors.bgElevated,
                      onChanged: (v) => setState(() => _curve = v),
                    ),
                  ),
                ),
                Text(
                  _curve.abs() < 0.15
                      ? 'STRAIGHT'
                      : (_curve < 0 ? 'LEFT BEND' : 'RIGHT BEND'),
                  style: const TextStyle(
                    color: ArcadeColors.cyan,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Text(
                            'POWER',
                            style: TextStyle(
                              color: ArcadeColors.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _powerValue > 0.92
                                ? 'OVERPOWER RISK!'
                                : '${(_powerValue * 100).round()}%',
                            style: TextStyle(
                              color: zoneColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 12,
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: <Color>[
                                      ArcadeColors.amber,
                                      ArcadeColors.emerald,
                                      ArcadeColors.emerald,
                                      ArcadeColors.coral,
                                    ],
                                    stops: <double>[0.0, 0.55, 0.90, 1.0],
                                  ),
                                ),
                              ),
                              FractionallySizedBox(
                                alignment: Alignment.centerRight,
                                widthFactor: (1.0 - _powerValue).clamp(0.0, 1.0),
                                child: Container(
                                  color: ArcadeColors.bgDeep.withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ArcadeButton(
                  label: 'SHOOT!',
                  icon: Icons.sports_soccer_rounded,
                  compact: true,
                  color: ArcadeColors.playerColor(_shooterIndex),
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: _shootBall,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Text(
        _phase == _PenaltyPhase.flying ? 'STRIKE IN FLIGHT...' : _outcomeText,
        style: TextStyle(
          color: _lastOutcome == _KickOutcome.goal
              ? ArcadeColors.emerald
              : _lastOutcome == _KickOutcome.pending
                  ? ArcadeColors.textSecondary
                  : ArcadeColors.coral,
          fontWeight: FontWeight.w900,
          fontSize: 14,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _PenaltyPitchPainter extends CustomPainter {
  _PenaltyPitchPainter({
    required this.phase,
    required this.selectedZone,
    required this.lockedDive,
    required this.flightProgress,
    required this.targetGx,
    required this.targetGy,
    required this.curve,
    required this.netRipple,
    required this.lastOutcome,
    required this.outcomeText,
    required this.shooterColor,
    required this.keeperColor,
  });

  final _PenaltyPhase phase;
  final _PenaltyZone selectedZone;
  final _KeeperDive lockedDive;
  final double flightProgress;
  final double targetGx;
  final double targetGy;
  final double curve;
  final double netRipple;
  final _KickOutcome lastOutcome;
  final String outcomeText;
  final Color shooterColor;
  final Color keeperColor;

  static Rect computeGoalRect(Size size) {
    final w = math.min(size.width * 0.84, 420.0);
    final h = math.min(size.height * 0.42, w * 0.46);
    return Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.34),
      width: w,
      height: h,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final goal = computeGoalRect(size);
    final horizonY = goal.bottom - 2;

    // Night stadium backdrop
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFF091022), Color(0xFF13203B)],
      ).createShader(Rect.fromLTWH(0, 0, w, horizonY));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, horizonY), skyPaint);

    // Floodlight cones
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          Colors.white.withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: Offset(w * 0.2, 16), radius: w * 0.35));
    canvas.drawCircle(Offset(w * 0.2, 16), w * 0.35, glowPaint);
    canvas.drawCircle(Offset(w * 0.8, 16), w * 0.35, glowPaint);

    // Turf with alternating stripes
    final turfRect = Rect.fromLTWH(0, horizonY, w, h - horizonY);
    canvas.drawRect(
      turfRect,
      Paint()..color = const Color(0xFF0E3B2B),
    );
    const stripeCount = 5;
    final stripeH = (h - horizonY) / stripeCount;
    for (int i = 0; i < stripeCount; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(0, horizonY + i * stripeH, w, stripeH),
        Paint()..color = const Color(0xFF124734),
      );
    }

    // Perspective penalty box lines
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final boxPath = Path()
      ..moveTo(goal.left - w * 0.08, horizonY)
      ..lineTo(goal.left - w * 0.22, h)
      ..moveTo(goal.right + w * 0.08, horizonY)
      ..lineTo(goal.right + w * 0.22, h)
      ..moveTo(goal.left - 24, horizonY + 18)
      ..lineTo(goal.right + 24, horizonY + 18);
    canvas.drawPath(boxPath, linePaint);

    // Penalty spot
    final spot = Offset(w * 0.5, h * 0.86);
    canvas.drawCircle(spot, 5.5, Paint()..color = Colors.white.withValues(alpha: 0.85));

    // Goal net with ripple
    final netRect = goal.deflate(4);
    final depthInset = goal.width * 0.06;
    final backRect = Rect.fromLTRB(
      netRect.left + depthInset,
      netRect.top + 8,
      netRect.right - depthInset,
      netRect.bottom - 4,
    );
    canvas.drawRect(
      backRect,
      Paint()..color = const Color(0xFF07111F).withValues(alpha: 0.55),
    );

    final netPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24 + netRipple * 0.25)
      ..strokeWidth = 1.0;
    const cols = 14;
    const rows = 6;
    for (int c = 0; c <= cols; c++) {
      final t = c / cols;
      final fx = netRect.left + netRect.width * t;
      final bx = backRect.left + backRect.width * t +
          math.sin(t * math.pi) * netRipple * 7 * math.sin(t * 12);
      canvas.drawLine(Offset(fx, netRect.top), Offset(bx, backRect.top), netPaint);
      canvas.drawLine(Offset(bx, backRect.top), Offset(bx, backRect.bottom), netPaint);
    }
    for (int r = 0; r <= rows; r++) {
      final t = r / rows;
      final y = backRect.top + backRect.height * t +
          math.sin(t * math.pi) * netRipple * 5;
      canvas.drawLine(Offset(backRect.left, y), Offset(backRect.right, y), netPaint);
    }

    // Target zones overlay when shooter aims
    if (phase == _PenaltyPhase.shooterAim) {
      for (final z in _PenaltyZone.values) {
        final pos = Offset(
          goal.center.dx + z.gx * goal.width * 0.5,
          goal.center.dy + z.gy * goal.height * 0.5,
        );
        final selected = z == selectedZone;
        canvas.drawCircle(
          pos,
          selected ? 16 : 12,
          Paint()
            ..color = (selected ? shooterColor : Colors.white)
                .withValues(alpha: selected ? 0.30 : 0.10),
        );
        canvas.drawCircle(
          pos,
          selected ? 16 : 12,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = selected ? 2.2 : 1.2
            ..color = (selected ? shooterColor : Colors.white)
                .withValues(alpha: selected ? 0.95 : 0.45),
        );
      }

      // Preview curved trajectory from spot to chosen zone
      final targetPt = Offset(
        goal.center.dx + selectedZone.gx * goal.width * 0.5,
        goal.center.dy + selectedZone.gy * goal.height * 0.5,
      );
      _drawDottedCurve(canvas, spot, targetPt, curve * 52, shooterColor);
    }

    // Animated Goalkeeper
    final diveT = (phase == _PenaltyPhase.flying || phase == _PenaltyPhase.postKick)
        ? Curves.easeOutCubic.transform((flightProgress * 1.25).clamp(0.0, 1.0))
        : 0.0;
    final keeperX = goal.center.dx +
        lockedDive.targetGx * (goal.width * 0.42) * diveT;
    final keeperY = goal.bottom - 18 - (lockedDive.side != 0 ? 10.0 * diveT : 0.0);
    final keeperTilt = lockedDive.side * 0.72 * diveT;
    _drawKeeper(canvas, Offset(keeperX, keeperY), keeperTilt, goal.height * 0.44);

    // Goalposts & Crossbar (drawn over keeper feet/net)
    final postPaint = Paint()
      ..color = ArcadeColors.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final framePath = Path()
      ..moveTo(goal.left, goal.bottom)
      ..lineTo(goal.left, goal.top)
      ..lineTo(goal.right, goal.top)
      ..lineTo(goal.right, goal.bottom);
    canvas.drawPath(framePath, postPaint);

    // Ball position & trail
    final targetOffset = Offset(
      goal.center.dx + targetGx * goal.width * 0.5,
      goal.center.dy + targetGy * goal.height * 0.5,
    );
    final t = (phase == _PenaltyPhase.flying || phase == _PenaltyPhase.postKick)
        ? flightProgress
        : 0.0;

    if (t > 0.01) {
      // Draw trail
      final trailPaint = Paint()
        ..color = shooterColor.withValues(alpha: 0.35)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5;
      Offset prev = spot;
      for (int s = 1; s <= 12; s++) {
        final st = t * (s / 12);
        final pt = _evalBallArc(spot, targetOffset, curve * 55, st);
        canvas.drawLine(prev, pt, trailPaint..strokeWidth = 2 + st * 4);
        prev = pt;
      }
    }

    final ballPos = _evalBallArc(spot, targetOffset, curve * 55, t);
    final ballRadius = 15.0 * (1.0 - 0.38 * t);

    // Turf shadow
    final shadowPos = Offset.lerp(
      spot + const Offset(0, 8),
      Offset(targetOffset.dx, horizonY + 8),
      t,
    )!;
    canvas.drawOval(
      Rect.fromCenter(center: shadowPos, width: ballRadius * 1.9, height: ballRadius * 0.7),
      Paint()..color = Colors.black.withValues(alpha: 0.38),
    );

    _drawSoccerBall(canvas, ballPos, ballRadius, t * 8.0);

    // Outcome callout badge
    if (phase == _PenaltyPhase.postKick && outcomeText.isNotEmpty) {
      final badgeColor = lastOutcome == _KickOutcome.goal
          ? ArcadeColors.emerald
          : ArcadeColors.coral;
      final tp = TextPainter(
        text: TextSpan(
          text: outcomeText,
          style: TextStyle(
            color: badgeColor,
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.0,
            shadows: <Shadow>[
              Shadow(color: Colors.black.withValues(alpha: 0.8), blurRadius: 12),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset((w - tp.width) / 2, goal.bottom + 20),
      );
    }
  }

  Offset _evalBallArc(Offset start, Offset end, double bend, double t) {
    final base = Offset.lerp(start, end, Curves.easeOut.transform(t))!;
    final lateral = math.sin(math.pi * t) * bend;
    final loft = -math.sin(math.pi * t) * 18.0;
    return Offset(base.dx + lateral, base.dy + loft);
  }

  void _drawDottedCurve(
    Canvas canvas,
    Offset start,
    Offset end,
    double bend,
    Color color,
  ) {
    final dotPaint = Paint()..color = color.withValues(alpha: 0.65);
    for (int i = 1; i <= 14; i++) {
      final t = i / 15.0;
      final pt = _evalBallArc(start, end, bend, t);
      canvas.drawCircle(pt, 2.4, dotPaint);
    }
  }

  void _drawKeeper(Canvas canvas, Offset center, double tilt, double height) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);

    final bodyPaint = Paint()..color = keeperColor;
    final limbPaint = Paint()
      ..color = keeperColor.withValues(alpha: 0.9)
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    // Legs
    canvas.drawLine(Offset(-6, height * 0.1), Offset(-11, height * 0.42), limbPaint);
    canvas.drawLine(Offset(6, height * 0.1), Offset(11, height * 0.42), limbPaint);

    // Torso
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(0, -height * 0.1), width: 22, height: height * 0.45),
        const Radius.circular(8),
      ),
      bodyPaint,
    );

    // Outstretched arms & gloves
    canvas.drawLine(Offset(-10, -height * 0.24), Offset(-28, -height * 0.44), limbPaint);
    canvas.drawLine(Offset(10, -height * 0.24), Offset(28, -height * 0.44), limbPaint);
    final glovePaint = Paint()..color = ArcadeColors.amber;
    canvas.drawCircle(Offset(-29, -height * 0.45), 6.0, glovePaint);
    canvas.drawCircle(Offset(29, -height * 0.45), 6.0, glovePaint);

    // Head
    canvas.drawCircle(Offset(0, -height * 0.42), 9.5, Paint()..color = ArcadeColors.textPrimary);
    canvas.restore();
  }

  void _drawSoccerBall(Canvas canvas, Offset center, double r, double angle) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.drawCircle(Offset.zero, r, Paint()..color = const Color(0xFFF5F7FB));
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF1F2A44),
    );
    final patchPaint = Paint()..color = const Color(0xFF1C253B);
    canvas.drawCircle(Offset.zero, r * 0.34, patchPaint);
    for (int i = 0; i < 5; i++) {
      final a = i * (2 * math.pi / 5);
      canvas.drawCircle(
        Offset(math.cos(a) * r * 0.72, math.sin(a) * r * 0.72),
        r * 0.20,
        patchPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PenaltyPitchPainter oldDelegate) => true;
}

// ===========================================================================
// 2. NEON BOWLING (GameId.bowling)
// ===========================================================================

class _BowlingPin {
  _BowlingPin({
    required this.id,
    required this.homeX,
    required this.homeY,
  })  : x = homeX,
        y = homeY;

  final int id;
  final double homeX;
  final double homeY;
  double x;
  double y;
  double vx = 0.0;
  double vy = 0.0;
  bool isDown = false;
  double tiltAngle = 0.0;
  double tiltVel = 0.0;

  void reset() {
    x = homeX;
    y = homeY;
    vx = 0.0;
    vy = 0.0;
    isDown = false;
    tiltAngle = 0.0;
    tiltVel = 0.0;
  }
}

class _BowlingPlayerCard {
  final List<List<int>> frameRolls =
      List<List<int>>.generate(5, (_) => <int>[]);

  List<int?> cumulativeTotals() {
    final flat = <int>[];
    final frameStartIndices = <int>[];
    for (int f = 0; f < 5; f++) {
      frameStartIndices.add(flat.length);
      flat.addAll(frameRolls[f]);
    }

    final result = List<int?>.filled(5, null);
    int running = 0;
    for (int f = 0; f < 5; f++) {
      final rolls = frameRolls[f];
      if (rolls.isEmpty) break;
      final idx = frameStartIndices[f];
      if (f < 4) {
        if (rolls[0] == 10) {
          if (idx + 2 < flat.length) {
            running += 10 + flat[idx + 1] + flat[idx + 2];
            result[f] = running;
          } else {
            break;
          }
        } else if (rolls.length >= 2) {
          final sum = rolls[0] + rolls[1];
          if (sum == 10) {
            if (idx + 2 < flat.length) {
              running += 10 + flat[idx + 2];
              result[f] = running;
            } else {
              break;
            }
          } else {
            running += sum;
            result[f] = running;
          }
        } else {
          break;
        }
      } else {
        // Frame 5 (final frame with bonus rules)
        final r0 = rolls[0];
        if (r0 == 10 || (rolls.length >= 2 && r0 + rolls[1] == 10)) {
          if (rolls.length >= 3) {
            running += rolls[0] + rolls[1] + rolls[2];
            result[f] = running;
          }
        } else if (rolls.length >= 2) {
          running += rolls[0] + rolls[1];
          result[f] = running;
        }
      }
    }
    return result;
  }

  int get currentScore {
    final totals = cumulativeTotals();
    for (int i = 4; i >= 0; i--) {
      if (totals[i] != null) return totals[i]!;
    }
    int partial = 0;
    for (final f in frameRolls) {
      for (final r in f) {
        partial += r;
      }
    }
    return partial;
  }
}

class _BowlingBotShot {
  const _BowlingBotShot({
    required this.startX,
    required this.vx,
    required this.vy,
    required this.spin,
  });

  final double startX;
  final double vx;
  final double vy;
  final double spin;
}

class _BowlingBotAI {
  static _BowlingBotShot planShot({
    required BotDifficulty difficulty,
    required List<_BowlingPin> pins,
    required math.Random rng,
  }) {
    final standing = pins.where((p) => !p.isDown).toList();
    double targetX = 0.04; // Classic 1-3 pocket
    double targetY = 0.18;
    double startX = 0.08;
    double spin = -0.35;

    if (standing.length < 10 && standing.isNotEmpty) {
      // Aim at centroid of remaining pins
      targetX = standing.fold<double>(0, (s, p) => s + p.x) / standing.length;
      targetY = standing.fold<double>(0, (s, p) => s + p.y) / standing.length;
      startX = targetX * 0.5;
      spin = -targetX * 0.2;
    }

    final noiseScale = switch (difficulty) {
      BotDifficulty.easy => 0.14,
      BotDifficulty.hard => 0.055,
      BotDifficulty.superHard => 0.015,
    };

    startX = (startX + _gaussianNoise(rng, noiseScale * 0.6)).clamp(-0.34, 0.34);
    final aimX = targetX + _gaussianNoise(rng, noiseScale);
    final speed = switch (difficulty) {
      BotDifficulty.easy => 1.05 + rng.nextDouble() * 0.28,
      BotDifficulty.hard => 1.25 + rng.nextDouble() * 0.18,
      BotDifficulty.superHard => 1.38 + rng.nextDouble() * 0.08,
    };

    final dx = aimX - startX;
    final dy = targetY - 0.86;
    final len = _hypot(dx, dy);
    final vx = (dx / len) * speed - spin * 0.16;
    final vy = (dy / len) * speed;

    return _BowlingBotShot(
      startX: startX,
      vx: vx,
      vy: vy,
      spin: spin + _gaussianNoise(rng, noiseScale * 0.8),
    );
  }
}

enum _BowlingPhase { aiming, rolling, settling }

class BowlingScreen extends StatefulWidget {
  const BowlingScreen({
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
  State<BowlingScreen> createState() => _BowlingScreenState();
}

class _BowlingScreenState extends State<BowlingScreen>
    with TickerProviderStateMixin {
  // Normalized lane coordinate space:
  // X in [-0.5, 0.5] (lane surface [-0.38, 0.38], gutters outside)
  // Y in [0.0, 1.0] (0.0 pin pit top, 0.84 foul line, 0.88 approach)
  static const double _laneHalfW = 0.38;
  static const double _ballRadius = 0.052;
  static const double _pinRadius = 0.025;
  static const double _approachY = 0.88;

  final math.Random _rng = math.Random();
  late final Ticker _physicsTicker;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late String _sessionId;
  late List<_BowlingPlayerCard> _cards;
  late List<_BowlingPin> _pins;
  final List<Offset> _ballTrail = <Offset>[];

  _BowlingPhase _phase = _BowlingPhase.aiming;
  int _activePlayer = 0;
  int _frameIndex = 0; // 0..4
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _callout = 'Slide ball & swipe up to bowl!';

  double _ballX = 0.0;
  double _ballY = _approachY;
  double _ballVx = 0.0;
  double _ballVy = 0.0;
  double _ballSpin = 0.0; // -1.0 .. 1.0
  double _ballRot = 0.0;
  bool _inGutter = false;
  double _rollElapsed = 0.0;

  Offset? _dragStart;
  Offset? _dragCurrent;

  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _settleTimer;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _physicsTicker = createTicker(_onPhysicsTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.bowling);
  }

  void _initFromConfig() {
    final cfg = _resolveMatchConfig(
      meta: GameCatalog.byId(GameId.bowling),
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

  List<_BowlingPin> _createRack() {
    final pins = <_BowlingPin>[];
    const rowSpacing = 0.056;
    const colSpacing = 0.066;
    const headY = 0.25;
    int id = 1;
    for (int row = 0; row < 4; row++) {
      final y = headY - row * rowSpacing;
      for (int col = 0; col <= row; col++) {
        final x = (col - row * 0.5) * colSpacing;
        pins.add(_BowlingPin(id: id++, homeX: x, homeY: y));
      }
    }
    return pins;
  }

  void _resetMatch() {
    _botTimer?.cancel();
    _settleTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'bowling_${DateTime.now().millisecondsSinceEpoch}';
    _cards = List<_BowlingPlayerCard>.generate(
        _playerCount, (_) => _BowlingPlayerCard());
    _pins = _createRack();
    _activePlayer = 0;
    _frameIndex = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _prepareRoll();
  }

  void _prepareRoll() {
    _phase = _BowlingPhase.aiming;
    _ballX = 0.0;
    _ballY = _approachY;
    _ballVx = 0.0;
    _ballVy = 0.0;
    _ballSpin = 0.0;
    _inGutter = false;
    _rollElapsed = 0.0;
    _ballTrail.clear();
    _dragStart = null;
    _dragCurrent = null;
    _callout = _isBotTurn
        ? '${_nameFor(_activePlayer)} lining up...'
        : 'Position ball, then swipe up with curve!';

    if (_isBotTurn && !_isFinished) {
      _botTimer?.cancel();
      _botTimer = Timer(const Duration(milliseconds: 650), () {
        if (!mounted || _isFinished || !_isBotTurn) return;
        final shot = _BowlingBotAI.planShot(
          difficulty: _difficulty,
          pins: _pins,
          rng: _rng,
        );
        setState(() {
          _ballX = shot.startX;
          _launchRoll(shot.vx, shot.vy, shot.spin);
        });
      });
    }
  }

  bool get _isBotTurn => _vsBot && _activePlayer > 0;

  String _nameFor(int idx) => _playerDisplayName(
        idx,
        vsBot: _vsBot,
        playerCount: _playerCount,
        names: _playerNames,
        difficulty: _difficulty,
      );

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _launchRoll(double vx, double vy, double spin) {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    _ballVx = vx;
    _ballVy = vy;
    _ballSpin = spin.clamp(-1.0, 1.0);
    _inGutter = false;
    _rollElapsed = 0.0;
    _phase = _BowlingPhase.rolling;
    _callout = '';
  }

  void _onPhysicsTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.035);
    _lastTick = elapsed;

    if (_isFinished || _phase != _BowlingPhase.rolling) return;

    _rollElapsed += dt;
    const subSteps = 4;
    final subDt = dt / subSteps;
    bool hitSounded = false;

    for (int step = 0; step < subSteps; step++) {
      // Ball motion
      if (_ballY > -0.10) {
        if (!_inGutter) {
          // Backend hook increases once past mid-lane oil (y < 0.55)
          final hookFactor = _ballY < 0.58 ? 0.42 : 0.14;
          _ballVx += _ballSpin * hookFactor * subDt;
        } else {
          // Channelled in gutter
          _ballVx = 0.0;
          _ballX = _ballX < 0 ? -(_laneHalfW + 0.055) : (_laneHalfW + 0.055);
        }

        _ballX += _ballVx * subDt;
        _ballY += _ballVy * subDt;
        _ballRot += (_ballVy.abs() * 7.0 + _ballSpin * 4.0) * subDt;

        // Gutter capture before pin deck
        if (!_inGutter && _ballY > 0.28 && _ballX.abs() > _laneHalfW - 0.01) {
          _inGutter = true;
          _callout = 'GUTTER!';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        }

        // Ball vs standing/moving pins
        final ballBody = _DiscBody(
          x: _ballX,
          y: _ballY,
          radius: _ballRadius,
          mass: 5.5,
          vx: _ballVx,
          vy: _ballVy,
        );
        for (final pin in _pins) {
          final pinBody = _DiscBody(
            x: pin.x,
            y: pin.y,
            radius: _pinRadius,
            mass: 1.0,
            vx: pin.vx,
            vy: pin.vy,
          );
          final impact = _resolveDiscCollision(ballBody, pinBody, restitution: 0.85);
          if (impact > 0.02) {
            _ballX = ballBody.x;
            _ballY = ballBody.y;
            _ballVx = ballBody.vx;
            _ballVy = ballBody.vy;
            pin.x = pinBody.x;
            pin.y = pinBody.y;
            pin.vx = pinBody.vx;
            pin.vy = pinBody.vy;
            if (!pin.isDown) {
              pin.isDown = true;
              pin.tiltVel = (pin.vx >= 0 ? 1 : -1) * (4.0 + impact * 6.0);
              hitSounded = true;
            }
          }
        }
      }

      // Pin vs Pin scatter collisions
      for (int i = 0; i < _pins.length; i++) {
        for (int j = i + 1; j < _pins.length; j++) {
          final a = _pins[i];
          final b = _pins[j];
          final bodyA = _DiscBody(
              x: a.x, y: a.y, radius: _pinRadius, mass: 1.0, vx: a.vx, vy: a.vy);
          final bodyB = _DiscBody(
              x: b.x, y: b.y, radius: _pinRadius, mass: 1.0, vx: b.vx, vy: b.vy);
          final impact = _resolveDiscCollision(bodyA, bodyB, restitution: 0.82);
          if (impact > 0.015) {
            a.x = bodyA.x;
            a.y = bodyA.y;
            a.vx = bodyA.vx;
            a.vy = bodyA.vy;
            b.x = bodyB.x;
            b.y = bodyB.y;
            b.vx = bodyB.vx;
            b.vy = bodyB.vy;
            if (!a.isDown && _hypot(a.vx, a.vy) > 0.14) {
              a.isDown = true;
              a.tiltVel = (a.vx >= 0 ? 1 : -1) * 5.0;
              hitSounded = true;
            }
            if (!b.isDown && _hypot(b.vx, b.vy) > 0.14) {
              b.isDown = true;
              b.tiltVel = (b.vx >= 0 ? 1 : -1) * 5.0;
              hitSounded = true;
            }
          }
        }
      }

      // Update pins & pit walls
      for (final pin in _pins) {
        pin.x += pin.vx * subDt;
        pin.y += pin.vy * subDt;
        pin.vx *= math.pow(0.28, subDt).toDouble();
        pin.vy *= math.pow(0.28, subDt).toDouble();
        if (pin.isDown) {
          pin.tiltAngle =
              (pin.tiltAngle + pin.tiltVel * subDt).clamp(-1.35, 1.35);
        }
        // Bounce inside pit sidewalls
        if (pin.x.abs() > _laneHalfW + 0.03) {
          pin.x = pin.x.sign * (_laneHalfW + 0.03);
          pin.vx = -pin.vx * 0.55;
        }
        if (pin.y < 0.03) {
          pin.y = 0.03;
          pin.vy = -pin.vy * 0.45;
        }
      }
    }

    if (hitSounded) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    }

    if (_ballY > 0.02) {
      _ballTrail.add(Offset(_ballX, _ballY));
      if (_ballTrail.length > 26) _ballTrail.removeAt(0);
    }

    // Check if simulation settled
    final ballDone = _ballY <= -0.06 || _rollElapsed > 3.2;
    final pinsStillMoving = _pins.any((p) => _hypot(p.vx, p.vy) > 0.04);

    if (mounted) setState(() {});

    if (ballDone && (!pinsStillMoving || _rollElapsed > 3.4)) {
      _finishRoll();
    }
  }

  void _finishRoll() {
    _phase = _BowlingPhase.settling;
    final card = _cards[_activePlayer];
    final rolls = card.frameRolls[_frameIndex];
    final totalDownNow = _pins.where((p) => p.isDown).length;
    final prevDownInRack = rolls.isEmpty
        ? 0
        : (_frameIndex == 4 &&
                (rolls[0] == 10 || (rolls.length == 2 && rolls[0] + rolls[1] == 10)))
            ? (rolls.length == 2 && rolls[0] == 10 && rolls[1] < 10
                ? rolls[1]
                : 0)
            : rolls[0];
    final knockedThisRoll = (totalDownNow - prevDownInRack).clamp(0, 10);
    rolls.add(knockedThisRoll);
    _moveCount++;

    String msg = knockedThisRoll == 0
        ? 'MISS!'
        : '$knockedThisRoll PINS!';
    bool resetPins = false;
    bool advanceTurn = false;

    if (_frameIndex < 4) {
      if (rolls.length == 1 && knockedThisRoll == 10) {
        msg = 'STRIKE! X';
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        advanceTurn = true;
        resetPins = true;
      } else if (rolls.length == 2) {
        if (rolls[0] + rolls[1] == 10) {
          msg = 'SPARE! /';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        }
        advanceTurn = true;
        resetPins = true;
      }
    } else {
      // Frame 5 bonus handling
      if (rolls.length == 1) {
        if (rolls[0] == 10) {
          msg = 'STRIKE! X';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
          resetPins = true;
        }
      } else if (rolls.length == 2) {
        if (rolls[0] == 10) {
          if (rolls[1] == 10) {
            msg = 'DOUBLE X!';
            ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
            resetPins = true;
          }
        } else if (rolls[0] + rolls[1] == 10) {
          msg = 'SPARE! BONUS BALL';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
          resetPins = true;
        } else {
          advanceTurn = true;
          resetPins = true;
        }
      } else {
        if (knockedThisRoll == 10) {
          msg = 'STRIKE! X';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        }
        advanceTurn = true;
        resetPins = true;
      }
    }

    setState(() {
      _callout = msg;
    });

    _settleTimer?.cancel();
    _settleTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      if (resetPins) {
        for (final p in _pins) {
          p.reset();
        }
      }
      if (advanceTurn) {
        if (_activePlayer < _playerCount - 1) {
          _activePlayer++;
        } else if (_frameIndex < 4) {
          _activePlayer = 0;
          _frameIndex++;
        } else {
          _completeMatch();
          return;
        }
      }
      setState(_prepareRoll);
    });
  }

  Future<void> _completeMatch() async {
    _isFinished = true;
    final scores = _cards.map((c) => c.currentScore).toList();
    int best = -1;
    int? winner;
    bool tied = false;
    for (int i = 0; i < scores.length; i++) {
      if (scores[i] > best) {
        best = scores[i];
        winner = i;
        tied = false;
      } else if (scores[i] == best) {
        tied = true;
      }
    }
    _winnerIndex = tied ? null : winner;
    _victorySummary = _winnerIndex == null
        ? '5-Frame Draw at $best pts!'
        : '${_nameFor(_winnerIndex!)} bowls $best pts to win!';

    ArcadeAudioService.instance.playSfx(
      (_winnerIndex == 0 || (!_vsBot && _winnerIndex != null))
          ? ArcadeSfx.win
          : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.bowling,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: scores,
      winnerIndex: _winnerIndex,
      durationSeconds: _elapsedSeconds,
    );

    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _settleTimer?.cancel();
    _physicsTicker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.bowling);
    final scores = _cards.map((c) => c.currentScore).toList();

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _nextDifficulty,
      statusBanner: 'Frame ${_frameIndex + 1} / 5 · $_callout',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () {
        setState(() {
          _vsBot = !_vsBot;
          if (_vsBot && _playerCount > 2) _playerCount = 2;
          _resetMatch();
        });
      },
      onChangePlayerCount: (c) {
        setState(() {
          _playerCount = c;
          _resetMatch();
        });
      },
      onRestart: () => setState(_resetMatch),
      onBack: () => Navigator.of(context).pop(),
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _buildBoard(),
    );
  }

  Widget _buildBoard() {
    return Column(
      children: <Widget>[
        _buildFrameScorecard(),
        const SizedBox(height: 8),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 0.56,
              child: LayoutBuilder(
                builder: (context, alleyConstraints) {
                  final w = math.max(1.0, alleyConstraints.maxWidth);
                  return GestureDetector(
                    onPanStart: (!_isFinished &&
                            !_isBotTurn &&
                            _phase == _BowlingPhase.aiming)
                        ? (d) => setState(() {
                              _dragStart = d.localPosition;
                              _dragCurrent = d.localPosition;
                            })
                        : null,
                    onPanUpdate: (!_isFinished &&
                            !_isBotTurn &&
                            _phase == _BowlingPhase.aiming)
                        ? (d) {
                            setState(() {
                              _dragCurrent = d.localPosition;
                              if (_dragStart != null) {
                                final dy = _dragStart!.dy - _dragCurrent!.dy;
                                if (dy < 16) {
                                  _ballX = ((_dragCurrent!.dx / w) - 0.5)
                                      .clamp(-0.34, 0.34);
                                  _dragStart = _dragCurrent;
                                }
                              }
                            });
                          }
                        : null,
                    onPanEnd: (!_isFinished &&
                            !_isBotTurn &&
                            _phase == _BowlingPhase.aiming)
                        ? (d) {
                            if (_dragStart == null || _dragCurrent == null) return;
                            final delta = _dragCurrent! - _dragStart!;
                            final upward = -delta.dy;
                            final velY = -d.velocity.pixelsPerSecond.dy;
                            if (upward > 28 || velY > 180) {
                              final speed = (0.95 +
                                      (upward / 220.0).clamp(0.0, 0.50) +
                                      (velY / 2400.0).clamp(0.0, 0.25))
                                  .clamp(0.95, 1.55);
                              final angleRatio = (delta.dx / math.max(40.0, upward))
                                  .clamp(-0.48, 0.48);
                              final spin = (_ballSpin.abs() > 0.05)
                                  ? _ballSpin
                                  : (-angleRatio * 0.9).clamp(-1.0, 1.0);
                              _launchRoll(
                                angleRatio * speed * 0.85,
                                -speed,
                                spin,
                              );
                            } else {
                              setState(() {
                                _dragStart = null;
                                _dragCurrent = null;
                              });
                            }
                          }
                        : null,
                    child: CustomPaint(
                      size: alleyConstraints.biggest,
                      painter: _BowlingAlleyPainter(
                        pins: _pins,
                        ballX: _ballX,
                        ballY: _ballY,
                        ballRot: _ballRot,
                        ballSpin: _ballSpin,
                        ballTrail: _ballTrail,
                        phase: _phase,
                        playerColor: ArcadeColors.playerColor(_activePlayer),
                        dragStart: _dragStart,
                        dragCurrent: _dragCurrent,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildApproachControls(),
      ],
    );
  }

  Widget _buildFrameScorecard() {
    final card = _cards[_activePlayer];
    final totals = card.cumulativeTotals();
    final color = ArcadeColors.playerColor(_activePlayer);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: List<Widget>.generate(5, (f) {
          final rolls = card.frameRolls[f];
          final active = f == _frameIndex;
          String r1 = '';
          String r2 = '';
          String r3 = '';
          if (rolls.isNotEmpty) {
            r1 = rolls[0] == 10
                ? 'X'
                : (rolls[0] == 0 ? '-' : '${rolls[0]}');
          }
          if (rolls.length >= 2) {
            if (f < 4) {
              r2 = rolls[0] + rolls[1] == 10
                  ? '/'
                  : (rolls[1] == 0 ? '-' : '${rolls[1]}');
            } else {
              r2 = rolls[1] == 10
                  ? 'X'
                  : (rolls[0] < 10 && rolls[0] + rolls[1] == 10
                      ? '/'
                      : (rolls[1] == 0 ? '-' : '${rolls[1]}'));
            }
          }
          if (rolls.length >= 3) {
            r3 = rolls[2] == 10
                ? 'X'
                : (rolls[2] == 0 ? '-' : '${rolls[2]}');
          }

          return Expanded(
            child: Container(
              margin: EdgeInsets.only(right: f < 4 ? 5 : 0),
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              decoration: BoxDecoration(
                color: active
                    ? color.withValues(alpha: 0.16)
                    : ArcadeColors.bgElevated.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: active ? color : ArcadeColors.borderSubtle,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    f == 4 ? '$r1 $r2 $r3'.trim() : '$r1 ${r2.isEmpty ? '·' : r2}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ArcadeColors.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    totals[f]?.toString() ?? '—',
                    style: TextStyle(
                      color: active ? color : ArcadeColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildApproachControls() {
    final enabled = !_isFinished && !_isBotTurn && _phase == _BowlingPhase.aiming;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text(
                'LANE',
                style: TextStyle(
                  color: ArcadeColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    value: _ballX,
                    min: -0.34,
                    max: 0.34,
                    activeColor: ArcadeColors.playerColor(_activePlayer),
                    onChanged: enabled
                        ? (v) => setState(() => _ballX = v)
                        : null,
                  ),
                ),
              ),
              const Text(
                'HOOK',
                style: TextStyle(
                  color: ArcadeColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    value: _ballSpin,
                    min: -1.0,
                    max: 1.0,
                    activeColor: ArcadeColors.amber,
                    onChanged: enabled
                        ? (v) => setState(() => _ballSpin = v)
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BowlingAlleyPainter extends CustomPainter {
  _BowlingAlleyPainter({
    required this.pins,
    required this.ballX,
    required this.ballY,
    required this.ballRot,
    required this.ballSpin,
    required this.ballTrail,
    required this.phase,
    required this.playerColor,
    required this.dragStart,
    required this.dragCurrent,
  });

  final List<_BowlingPin> pins;
  final double ballX;
  final double ballY;
  final double ballRot;
  final double ballSpin;
  final List<Offset> ballTrail;
  final _BowlingPhase phase;
  final Color playerColor;
  final Offset? dragStart;
  final Offset? dragCurrent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    Offset toPx(double lx, double ly) => Offset((lx + 0.5) * w, ly * h);

    // Outer frame & gutters
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18)),
      Paint()..color = const Color(0xFF0A0F1C),
    );

    final laneLeft = toPx(-0.38, 0).dx;
    final laneRight = toPx(0.38, 0).dx;
    final laneRect = Rect.fromLTRB(laneLeft, 8, laneRight, h - 8);

    // Gutters
    final gutterPaint = Paint()..color = const Color(0xFF060912);
    canvas.drawRect(Rect.fromLTRB(8, 8, laneLeft, h - 8), gutterPaint);
    canvas.drawRect(Rect.fromLTRB(laneRight, 8, w - 8, h - 8), gutterPaint);

    // Neon hardwood lane planks
    canvas.drawRect(
      laneRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF1F2B47),
            Color(0xFF283656),
            Color(0xFF1C2740),
          ],
        ).createShader(laneRect),
    );

    final plankPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1.0;
    for (int i = 1; i < 10; i++) {
      final px = laneLeft + laneRect.width * (i / 10);
      canvas.drawLine(Offset(px, 8), Offset(px, h - 8), plankPaint);
    }

    // Pin pit backdrop at top
    canvas.drawRect(
      Rect.fromLTRB(laneLeft, 8, laneRight, h * 0.08),
      Paint()..color = const Color(0xFF090E1A),
    );

    // Foul line
    final foulY = toPx(0, 0.81).dy;
    canvas.drawLine(
      Offset(laneLeft, foulY),
      Offset(laneRight, foulY),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.75)
        ..strokeWidth = 2.5,
    );

    // 7 Aiming chevron arrows
    final arrowPaint = Paint()
      ..color = ArcadeColors.amber.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final arrowY = toPx(0, 0.62).dy;
    for (int i = -3; i <= 3; i++) {
      final ax = toPx(i * 0.095, 0.62).dx;
      final path = Path()
        ..moveTo(ax - 5, arrowY + 6)
        ..lineTo(ax, arrowY)
        ..lineTo(ax + 5, arrowY + 6);
      canvas.drawPath(path, arrowPaint);
    }

    // Aim trajectory preview when aiming
    if (phase == _BowlingPhase.aiming) {
      double vxDir = 0.0;
      if (dragStart != null && dragCurrent != null) {
        final d = dragCurrent! - dragStart!;
        if (-d.dy > 14) {
          vxDir = (d.dx / math.max(30.0, -d.dy)).clamp(-0.48, 0.48);
        }
      }
      final dotPaint = Paint()..color = playerColor.withValues(alpha: 0.55);
      for (int s = 1; s <= 12; s++) {
        final t = s / 12.0;
        final py = 0.88 - t * 0.66;
        final hook = py < 0.58 ? ballSpin * 0.22 * (0.58 - py) : 0.0;
        final px = (ballX + vxDir * t * 0.65 + hook).clamp(-0.44, 0.44);
        canvas.drawCircle(toPx(px, py), 2.5, dotPaint);
      }
    }

    // Ball trail
    for (int i = 0; i < ballTrail.length; i++) {
      final alpha = (i / ballTrail.length) * 0.35;
      final pt = toPx(ballTrail[i].dx, ballTrail[i].dy);
      canvas.drawCircle(
        pt,
        w * 0.048 * (0.4 + 0.6 * (i / ballTrail.length)),
        Paint()..color = playerColor.withValues(alpha: alpha),
      );
    }

    // Pins
    final pinR = w * 0.025;
    for (final pin in pins) {
      final pos = toPx(pin.x, pin.y);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      if (pin.isDown) {
        canvas.rotate(pin.tiltAngle);
      }
      // Shadow
      canvas.drawCircle(
        const Offset(2, 3),
        pinR,
        Paint()..color = Colors.black.withValues(alpha: 0.35),
      );
      if (!pin.isDown) {
        canvas.drawCircle(Offset.zero, pinR, Paint()..color = const Color(0xFFF4F7FF));
        canvas.drawCircle(
          Offset.zero,
          pinR * 0.62,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = ArcadeColors.coral,
        );
      } else {
        // Fallen elongated pin body
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: pinR * 1.1, height: pinR * 2.8),
            Radius.circular(pinR * 0.5),
          ),
          Paint()..color = const Color(0xFFCAD4EB).withValues(alpha: 0.82),
        );
      }
      canvas.restore();
    }

    // Bowling ball
    if (ballY > -0.05) {
      final bPos = toPx(ballX, ballY);
      final br = w * 0.052;
      canvas.drawCircle(
        bPos + const Offset(2, 4),
        br,
        Paint()..color = Colors.black.withValues(alpha: 0.45),
      );
      canvas.save();
      canvas.translate(bPos.dx, bPos.dy);
      canvas.rotate(ballRot);
      canvas.drawCircle(
        Offset.zero,
        br,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            colors: <Color>[
              Colors.white.withValues(alpha: 0.9),
              playerColor,
              playerColor.withValues(alpha: 0.45),
            ],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: br)),
      );
      // Finger holes
      final holePaint = Paint()..color = ArcadeColors.bgDeep;
      canvas.drawCircle(Offset(-br * 0.22, -br * 0.28), br * 0.14, holePaint);
      canvas.drawCircle(Offset(br * 0.16, -br * 0.28), br * 0.14, holePaint);
      canvas.drawCircle(Offset(-br * 0.03, -br * 0.02), br * 0.15, holePaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BowlingAlleyPainter oldDelegate) => true;
}

// ===========================================================================
// 3. 8-BALL POOL (GameId.pool)
// ===========================================================================

enum _PoolBallGroup { cue, cyan, coral, eight }

class _PoolBall {
  _PoolBall({
    required this.id,
    required this.group,
    required this.x,
    required this.y,
  });

  final int id;
  final _PoolBallGroup group;
  double x;
  double y;
  double vx = 0.0;
  double vy = 0.0;
  bool pocketed = false;
}

class _PoolShot {
  const _PoolShot({required this.vx, required this.vy});
  final double vx;
  final double vy;
}

class _PoolBotAI {
  static _PoolShot chooseShot({
    required BotDifficulty difficulty,
    required List<_PoolBall> balls,
    required List<Offset> pockets,
    required _PoolBallGroup? botGroup,
    required double ballRadius,
    required math.Random rng,
  }) {
    final cue = balls.firstWhere((b) => b.group == _PoolBallGroup.cue);
    final ownRemaining = balls
        .where((b) => !b.pocketed && b.group == botGroup)
        .toList();

    List<_PoolBall> targets;
    if (botGroup == null) {
      targets = balls
          .where((b) =>
              !b.pocketed &&
              (b.group == _PoolBallGroup.cyan || b.group == _PoolBallGroup.coral))
          .toList();
    } else if (ownRemaining.isEmpty) {
      targets = balls
          .where((b) => !b.pocketed && b.group == _PoolBallGroup.eight)
          .toList();
    } else {
      targets = ownRemaining;
    }

    if (targets.isEmpty) {
      return const _PoolShot(vx: 0.0, vy: -1.8);
    }

    double bestScore = -1e9;
    double bestAimX = targets.first.x - cue.x;
    double bestAimY = targets.first.y - cue.y;
    double bestPower = 2.4;

    for (final target in targets) {
      for (final pocket in pockets) {
        final toPocketX = pocket.dx - target.x;
        final toPocketY = pocket.dy - target.y;
        final distToPocket = _hypot(toPocketX, toPocketY);
        if (distToPocket < 1e-4) continue;
        final pnx = toPocketX / distToPocket;
        final pny = toPocketY / distToPocket;

        // Ghost ball point behind target along pocket line
        final ghostX = target.x - pnx * (ballRadius * 2.02);
        final ghostY = target.y - pny * (ballRadius * 2.02);

        if (ghostX.abs() > 0.96 || ghostY.abs() > 1.72) continue;

        final cueToGhostX = ghostX - cue.x;
        final cueToGhostY = ghostY - cue.y;
        final distCue = _hypot(cueToGhostX, cueToGhostY);
        if (distCue < 1e-4) continue;
        final cnx = cueToGhostX / distCue;
        final cny = cueToGhostY / distCue;

        // Cut angle alignment
        final dot = cnx * pnx + cny * pny;
        if (dot <= 0.18) continue;

        // Check path occlusion
        bool blocked = false;
        for (final other in balls) {
          if (other.pocketed || other.id == cue.id || other.id == target.id) {
            continue;
          }
          if (_segmentHitsDisc(
                  cue.x, cue.y, ghostX, ghostY, other.x, other.y, ballRadius * 2.05) ||
              _segmentHitsDisc(target.x, target.y, pocket.dx, pocket.dy,
                  other.x, other.y, ballRadius * 2.02)) {
            blocked = true;
            break;
          }
        }

        double score = dot * 120.0 - distToPocket * 18.0 - distCue * 12.0;
        if (blocked) score -= 180.0;
        if (difficulty == BotDifficulty.easy) {
          score += _gaussianNoise(rng, 25.0);
        }

        if (score > bestScore) {
          bestScore = score;
          bestAimX = cnx;
          bestAimY = cny;
          bestPower = (1.75 + (distCue + distToPocket) * 0.45 / math.max(0.35, dot))
              .clamp(1.65, 3.35);
        }
      }
    }

    final baseAngle = math.atan2(bestAimY, bestAimX);
    final jitterRad = switch (difficulty) {
      BotDifficulty.easy => _gaussianNoise(rng, 0.16), // ~9 deg
      BotDifficulty.hard => _gaussianNoise(rng, 0.045), // ~2.5 deg
      BotDifficulty.superHard => _gaussianNoise(rng, 0.008), // ~0.45 deg
    };
    final angle = baseAngle + jitterRad;
    final powerScale = difficulty == BotDifficulty.easy
        ? (0.85 + rng.nextDouble() * 0.3)
        : 1.0;

    return _PoolShot(
      vx: math.cos(angle) * bestPower * powerScale,
      vy: math.sin(angle) * bestPower * powerScale,
    );
  }
}

enum _PoolPhase { aiming, moving, ballInHand }

class PoolScreen extends StatefulWidget {
  const PoolScreen({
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
  State<PoolScreen> createState() => _PoolScreenState();
}

class _PoolScreenState extends State<PoolScreen> with TickerProviderStateMixin {
  // Normalized table dimensions: X in [-1.0, 1.0], Y in [-1.75, 1.75]
  static const double _tableHalfW = 1.0;
  static const double _tableHalfH = 1.75;
  static const double _ballRadius = 0.072;
  static const double _pocketRadius = 0.132;

  static const List<Offset> _pockets = <Offset>[
    Offset(-_tableHalfW + 0.02, -_tableHalfH + 0.02),
    Offset(_tableHalfW - 0.02, -_tableHalfH + 0.02),
    Offset(-_tableHalfW - 0.02, 0.0),
    Offset(_tableHalfW + 0.02, 0.0),
    Offset(-_tableHalfW + 0.02, _tableHalfH - 0.02),
    Offset(_tableHalfW - 0.02, _tableHalfH - 0.02),
  ];

  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late String _sessionId;
  late List<_PoolBall> _balls;
  final List<_PoolBall> _shotPocketed = <_PoolBall>[];

  _PoolPhase _phase = _PoolPhase.aiming;
  int _activePlayer = 0;
  _PoolBallGroup? _p0Group;
  _PoolBallGroup? _p1Group;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _callout = 'Drag back from cue ball to break!';

  double _aimPower = 0.0; // 0..1
  double _aimAngle = -math.pi / 2;
  bool _isAiming = false;

  Timer? _clockTimer;
  Timer? _botTimer;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.pool);
  }

  void _initFromConfig() {
    final cfg = _resolveMatchConfig(
      meta: GameCatalog.byId(GameId.pool),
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
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'pool_${DateTime.now().millisecondsSinceEpoch}';
    _activePlayer = 0;
    _p0Group = null;
    _p1Group = null;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _phase = _PoolPhase.aiming;
    _isAiming = false;
    _aimPower = 0.0;
    _callout = 'Open table · Drag back from cue ball to shoot!';
    _buildRack();
  }

  void _buildRack() {
    // 11 object balls (5 Cyan, 5 Coral, 1 Black 8-ball) in 1-2-3-4-1 tight hex rack
    const d = _ballRadius * 2.04;
    const rowDy = d * 0.866;
    const apexY = -0.78;
    // Order: alternating cyan/coral with 8-ball dead center of row 2
    const groups = <_PoolBallGroup>[
      _PoolBallGroup.cyan, // R0
      _PoolBallGroup.coral, _PoolBallGroup.cyan, // R1
      _PoolBallGroup.cyan, _PoolBallGroup.eight, _PoolBallGroup.coral, // R2
      _PoolBallGroup.coral, _PoolBallGroup.cyan, _PoolBallGroup.coral, _PoolBallGroup.cyan, // R3
      _PoolBallGroup.coral, // R4 tail
    ];
    const offsets = <Offset>[
      Offset(0, 0),
      Offset(-0.5 * d, -rowDy),
      Offset(0.5 * d, -rowDy),
      Offset(-d, -2 * rowDy),
      Offset(0, -2 * rowDy),
      Offset(d, -2 * rowDy),
      Offset(-1.5 * d, -3 * rowDy),
      Offset(-0.5 * d, -3 * rowDy),
      Offset(0.5 * d, -3 * rowDy),
      Offset(1.5 * d, -3 * rowDy),
      Offset(0, -4 * rowDy),
    ];

    _balls = <_PoolBall>[
      _PoolBall(id: 0, group: _PoolBallGroup.cue, x: 0.0, y: 0.96),
      for (int i = 0; i < groups.length; i++)
        _PoolBall(
          id: i + 1,
          group: groups[i],
          x: offsets[i].dx,
          y: apexY + offsets[i].dy,
        ),
    ];
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  bool get _isBotTurn => _vsBot && _activePlayer == 1;

  String _nameFor(int idx) => _playerDisplayName(
        idx,
        vsBot: _vsBot,
        playerCount: 2,
        names: _playerNames,
        difficulty: _difficulty,
      );

  _PoolBall get _cueBall => _balls[0];

  List<int> get _scores {
    final p0Count = _p0Group == null
        ? 0
        : _balls.where((b) => b.group == _p0Group && b.pocketed).length;
    final p1Count = _p1Group == null
        ? 0
        : _balls.where((b) => b.group == _p1Group && b.pocketed).length;
    return <int>[p0Count, p1Count];
  }

  void _scheduleBotShot() {
    _botTimer?.cancel();
    _botTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _isFinished || !_isBotTurn) return;
      if (_phase == _PoolPhase.ballInHand) {
        // Place cue ball cleanly in open spot near lower-center
        final placed = _findOpenCueSpot();
        _cueBall.x = placed.dx;
        _cueBall.y = placed.dy;
        _cueBall.pocketed = false;
        _phase = _PoolPhase.aiming;
      }
      final shot = _PoolBotAI.chooseShot(
        difficulty: _difficulty,
        balls: _balls,
        pockets: _pockets,
        botGroup: _p1Group,
        ballRadius: _ballRadius,
        rng: _rng,
      );
      _executeShot(shot.vx, shot.vy);
    });
  }

  Offset _findOpenCueSpot() {
    for (double y = 0.95; y >= -1.2; y -= 0.25) {
      for (double x = 0.0; x.abs() <= 0.72; x = x <= 0 ? -x + 0.18 : -x) {
        if (!_overlapsAnyBall(x, y)) return Offset(x, y);
      }
    }
    return const Offset(0.0, 0.96);
  }

  bool _overlapsAnyBall(double x, double y) {
    for (final b in _balls) {
      if (b.id == 0 || b.pocketed) continue;
      if (_hypot(b.x - x, b.y - y) < _ballRadius * 2.15) return true;
    }
    return false;
  }

  void _executeShot(double vx, double vy) {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    _shotPocketed.clear();
    _cueBall.vx = vx;
    _cueBall.vy = vy;
    _isAiming = false;
    _aimPower = 0.0;
    _moveCount++;
    setState(() {
      _phase = _PoolPhase.moving;
      _callout = '${_nameFor(_activePlayer)} shoots...';
    });
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.035);
    _lastTick = elapsed;

    if (_isFinished || _phase != _PoolPhase.moving) return;

    const subSteps = 5;
    final subDt = dt / subSteps;
    bool clacked = false;

    for (int step = 0; step < subSteps; step++) {
      for (final b in _balls) {
        if (b.pocketed) continue;
        b.x += b.vx * subDt;
        b.y += b.vy * subDt;

        // Exponential + linear felt damping for crisp settling
        final speed = _hypot(b.vx, b.vy);
        if (speed > 0) {
          final damp = math.pow(0.42, subDt).toDouble();
          b.vx *= damp;
          b.vy *= damp;
          final decel = 0.16 * subDt;
          if (speed <= decel) {
            b.vx = 0.0;
            b.vy = 0.0;
          } else {
            final factor = (speed - decel) / speed;
            b.vx *= factor;
            b.vy *= factor;
          }
        }

        // Pocket detection before rail bounce
        bool dropped = false;
        for (final p in _pockets) {
          if (_hypot(b.x - p.dx, b.y - p.dy) < _pocketRadius) {
            b.pocketed = true;
            b.vx = 0.0;
            b.vy = 0.0;
            _shotPocketed.add(b);
            ArcadeAudioService.instance.playSfx(
              b.group == _PoolBallGroup.cue ? ArcadeSfx.error : ArcadeSfx.score,
            );
            dropped = true;
            break;
          }
        }
        if (dropped) continue;

        // Cushion rail bounces (leave small pocket jaw openings)
        final nearSidePocketY = b.y.abs() < _pocketRadius * 0.95;
        final nearCornerX = b.x.abs() > _tableHalfW - _pocketRadius * 0.85;
        final nearCornerY = b.y.abs() > _tableHalfH - _pocketRadius * 0.85;

        if (!nearSidePocketY && !(nearCornerX && nearCornerY)) {
          if (b.x - _ballRadius < -_tableHalfW) {
            b.x = -_tableHalfW + _ballRadius;
            b.vx = -b.vx * 0.86;
          } else if (b.x + _ballRadius > _tableHalfW) {
            b.x = _tableHalfW - _ballRadius;
            b.vx = -b.vx * 0.86;
          }
          if (b.y - _ballRadius < -_tableHalfH) {
            b.y = -_tableHalfH + _ballRadius;
            b.vy = -b.vy * 0.86;
          } else if (b.y + _ballRadius > _tableHalfH) {
            b.y = _tableHalfH - _ballRadius;
            b.vy = -b.vy * 0.86;
          }
        }
      }

      // Ball-to-ball elastic collisions
      for (int i = 0; i < _balls.length; i++) {
        if (_balls[i].pocketed) continue;
        for (int j = i + 1; j < _balls.length; j++) {
          if (_balls[j].pocketed) continue;
          final a = _balls[i];
          final b = _balls[j];
          final bodyA = _DiscBody(
              x: a.x, y: a.y, radius: _ballRadius, mass: 1.0, vx: a.vx, vy: a.vy);
          final bodyB = _DiscBody(
              x: b.x, y: b.y, radius: _ballRadius, mass: 1.0, vx: b.vx, vy: b.vy);
          final impact = _resolveDiscCollision(bodyA, bodyB, restitution: 0.94);
          if (impact > 0.04) {
            a.x = bodyA.x;
            a.y = bodyA.y;
            a.vx = bodyA.vx;
            a.vy = bodyA.vy;
            b.x = bodyB.x;
            b.y = bodyB.y;
            b.vx = bodyB.vx;
            b.vy = bodyB.vy;
            if (impact > 0.15) clacked = true;
          }
        }
      }
    }

    if (clacked) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    }

    final anyMoving = _balls
        .any((b) => !b.pocketed && (b.vx.abs() > 0.005 || b.vy.abs() > 0.005));

    if (mounted) setState(() {});

    if (!anyMoving) {
      _resolveShotEnd();
    }
  }

  void _resolveShotEnd() {
    final scratched = _shotPocketed.any((b) => b.group == _PoolBallGroup.cue);
    final eightPocketed =
        _shotPocketed.any((b) => b.group == _PoolBallGroup.eight);
    final activeGroup = _activePlayer == 0 ? _p0Group : _p1Group;
    final opponent = 1 - _activePlayer;

    // 8-ball sunk check
    if (eightPocketed) {
      final clearedOwn = activeGroup != null &&
          _balls.every((b) => b.group != activeGroup || b.pocketed);
      if (scratched || !clearedOwn) {
        _finishMatch(
          opponent,
          '${_nameFor(_activePlayer)} sunk the 8-ball early! ${_nameFor(opponent)} wins!',
        );
      } else {
        _finishMatch(
          _activePlayer,
          '${_nameFor(_activePlayer)} sinks the 8-ball cleanly!',
        );
      }
      return;
    }

    // Assign groups if open table and a colored ball was sunk without scratch
    bool sankOwn = false;
    final coloredSunk = _shotPocketed
        .where((b) =>
            b.group == _PoolBallGroup.cyan || b.group == _PoolBallGroup.coral)
        .toList();

    if (_p0Group == null && coloredSunk.isNotEmpty && !scratched) {
      final firstColor = coloredSunk.first.group;
      if (_activePlayer == 0) {
        _p0Group = firstColor;
        _p1Group = firstColor == _PoolBallGroup.cyan
            ? _PoolBallGroup.coral
            : _PoolBallGroup.cyan;
      } else {
        _p1Group = firstColor;
        _p0Group = firstColor == _PoolBallGroup.cyan
            ? _PoolBallGroup.coral
            : _PoolBallGroup.cyan;
      }
      sankOwn = true;
    } else if (activeGroup != null) {
      sankOwn = coloredSunk.any((b) => b.group == activeGroup);
    }

    if (scratched) {
      _activePlayer = opponent;
      final spot = _findOpenCueSpot();
      _cueBall.x = spot.dx;
      _cueBall.y = spot.dy;
      _cueBall.pocketed = false;
      setState(() {
        _phase = _PoolPhase.ballInHand;
        _callout = 'SCRATCH! ${_nameFor(_activePlayer)} has Ball-in-Hand';
      });
      if (_isBotTurn) _scheduleBotShot();
      return;
    }

    if (sankOwn) {
      setState(() {
        _phase = _PoolPhase.aiming;
        _callout = '${_nameFor(_activePlayer)} sinks own ball · Shoot again!';
      });
    } else {
      _activePlayer = opponent;
      setState(() {
        _phase = _PoolPhase.aiming;
        _callout = '${_nameFor(_activePlayer)}\'s turn';
      });
    }

    if (_isBotTurn) _scheduleBotShot();
  }

  Future<void> _finishMatch(int winner, String summary) async {
    _botTimer?.cancel();
    _isFinished = true;
    _winnerIndex = winner;
    _victorySummary = summary;
    ArcadeAudioService.instance.playSfx(
      (winner == 0 || !_vsBot) ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.pool,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );

    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  Offset _pxToTable(Offset px, Size size) {
    final nx = (px.dx / size.width) * 2.0 - 1.0;
    final ny = ((px.dy / size.height) * 2.0 - 1.0) * _tableHalfH;
    return Offset(nx.clamp(-_tableHalfW, _tableHalfW), ny.clamp(-_tableHalfH, _tableHalfH));
  }

  void _onPanStart(DragStartDetails d, Size size) {
    if (_isFinished || _isBotTurn) return;
    final pos = _pxToTable(d.localPosition, size);

    if (_phase == _PoolPhase.ballInHand) {
      if (!_overlapsAnyBall(pos.dx, pos.dy)) {
        setState(() {
          _cueBall.x = pos.dx.clamp(-_tableHalfW + _ballRadius, _tableHalfW - _ballRadius);
          _cueBall.y = pos.dy.clamp(-_tableHalfH + _ballRadius, _tableHalfH - _ballRadius);
        });
      }
      return;
    }

    if (_phase != _PoolPhase.aiming) return;
    setState(() {
      _isAiming = true;
      _updateAimFromPull(pos);
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_isFinished || _isBotTurn) return;
    final pos = _pxToTable(d.localPosition, size);

    if (_phase == _PoolPhase.ballInHand) {
      final cx = pos.dx.clamp(-_tableHalfW + _ballRadius, _tableHalfW - _ballRadius);
      final cy = pos.dy.clamp(-_tableHalfH + _ballRadius, _tableHalfH - _ballRadius);
      if (!_overlapsAnyBall(cx, cy)) {
        setState(() {
          _cueBall.x = cx;
          _cueBall.y = cy;
        });
      }
      return;
    }

    if (_isAiming && _phase == _PoolPhase.aiming) {
      setState(() {
        _updateAimFromPull(pos);
      });
    }
  }

  void _updateAimFromPull(Offset pull) {
    final dx = _cueBall.x - pull.dx;
    final dy = _cueBall.y - pull.dy;
    final dist = _hypot(dx, dy);
    if (dist > 0.05) {
      _aimAngle = math.atan2(dy, dx);
      _aimPower = ((dist - 0.05) / 0.85).clamp(0.0, 1.0);
    } else {
      _aimPower = 0.0;
    }
  }

  void _onPanEnd(DragEndDetails _) {
    if (_phase == _PoolPhase.ballInHand && !_isBotTurn) {
      setState(() {
        _phase = _PoolPhase.aiming;
        _callout = 'Cue ball placed · Drag back to shoot!';
      });
      return;
    }

    if (!_isAiming || _phase != _PoolPhase.aiming) return;
    if (_aimPower < 0.06) {
      setState(() {
        _isAiming = false;
        _aimPower = 0.0;
      });
      return;
    }
    final speed = 1.15 + _aimPower * 2.75;
    _executeShot(math.cos(_aimAngle) * speed, math.sin(_aimAngle) * speed);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pool);
    final p0ColorLabel = _p0Group == null
        ? 'OPEN'
        : (_p0Group == _PoolBallGroup.cyan ? 'CYAN' : 'CORAL');
    final p1ColorLabel = _p1Group == null
        ? 'OPEN'
        : (_p1Group == _PoolBallGroup.cyan ? 'CYAN' : 'CORAL');

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _nextDifficulty,
      statusBanner: '$_callout · P1:$p0ColorLabel | P2:$p1ColorLabel',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () {
        setState(() {
          _vsBot = !_vsBot;
          _resetMatch();
        });
      },
      onRestart: () => setState(_resetMatch),
      onBack: () => Navigator.of(context).pop(),
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _buildBoard(),
    );
  }

  Widget _buildBoard() {
    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1.0 / _tableHalfH,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  return GestureDetector(
                    onPanStart: (d) => _onPanStart(d, size),
                    onPanUpdate: (d) => _onPanUpdate(d, size),
                    onPanEnd: _onPanEnd,
                    child: CustomPaint(
                      size: size,
                      painter: _PoolTablePainter(
                        balls: _balls,
                        pockets: _pockets,
                        ballRadius: _ballRadius,
                        pocketRadius: _pocketRadius,
                        tableHalfW: _tableHalfW,
                        tableHalfH: _tableHalfH,
                        isAiming: _isAiming && _aimPower > 0.05,
                        aimAngle: _aimAngle,
                        aimPower: _aimPower,
                        ballInHand: _phase == _PoolPhase.ballInHand,
                        activeColor: ArcadeColors.playerColor(_activePlayer),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildPowerBar(),
      ],
    );
  }

  Widget _buildPowerBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            _phase == _PoolPhase.ballInHand
                ? Icons.open_with_rounded
                : Icons.my_location_rounded,
            size: 16,
            color: ArcadeColors.playerColor(_activePlayer),
          ),
          const SizedBox(width: 8),
          Text(
            _phase == _PoolPhase.ballInHand
                ? 'DRAG CUE BALL'
                : 'SHOT POWER ${(_aimPower * 100).round()}%',
            style: const TextStyle(
              color: ArcadeColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _isAiming ? _aimPower : 0.0,
                minHeight: 8,
                backgroundColor: ArcadeColors.bgElevated,
                valueColor: AlwaysStoppedAnimation<Color>(
                  _aimPower > 0.78 ? ArcadeColors.coral : ArcadeColors.emerald,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PoolTablePainter extends CustomPainter {
  _PoolTablePainter({
    required this.balls,
    required this.pockets,
    required this.ballRadius,
    required this.pocketRadius,
    required this.tableHalfW,
    required this.tableHalfH,
    required this.isAiming,
    required this.aimAngle,
    required this.aimPower,
    required this.ballInHand,
    required this.activeColor,
  });

  final List<_PoolBall> balls;
  final List<Offset> pockets;
  final double ballRadius;
  final double pocketRadius;
  final double tableHalfW;
  final double tableHalfH;
  final bool isAiming;
  final double aimAngle;
  final double aimPower;
  final bool ballInHand;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final railPad = w * 0.065;
    final inner = Rect.fromLTRB(railPad, railPad, w - railPad, h - railPad);

    Offset toPx(double tx, double ty) {
      final nx = (tx + tableHalfW) / (2 * tableHalfW);
      final ny = (ty + tableHalfH) / (2 * tableHalfH);
      return Offset(
        inner.left + nx * inner.width,
        inner.top + ny * inner.height,
      );
    }

    final rPx = (ballRadius / (2 * tableHalfW)) * inner.width;
    final pPx = (pocketRadius / (2 * tableHalfW)) * inner.width;

    // Outer mahogany-arcade frame
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF3E2418), Color(0xFF28160F)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = ArcadeColors.amber.withValues(alpha: 0.3),
    );

    // Diamond rail sights
    final sightPaint = Paint()..color = ArcadeColors.amber.withValues(alpha: 0.7);
    for (int i = 1; i <= 3; i++) {
      final sy = inner.top + inner.height * (i / 4);
      if (i != 2) {
        canvas.drawCircle(Offset(railPad * 0.5, sy), 2.5, sightPaint);
        canvas.drawCircle(Offset(w - railPad * 0.5, sy), 2.5, sightPaint);
      }
    }

    // Felt surface
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, const Radius.circular(12)),
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFF0E6852), Color(0xFF094738)],
        ).createShader(inner),
    );

    // Head string & break spot
    final headY = toPx(0, 0.96).dy;
    canvas.drawLine(
      Offset(inner.left, headY),
      Offset(inner.right, headY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = 1.3,
    );
    canvas.drawCircle(
      toPx(0, -0.78),
      3.5,
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    );

    // 6 Pockets
    for (final p in pockets) {
      final pp = toPx(p.dx, p.dy);
      canvas.drawCircle(pp, pPx * 1.06, Paint()..color = const Color(0xFF1A100B));
      canvas.drawCircle(pp, pPx * 0.86, Paint()..color = const Color(0xFF05070C));
    }

    // Raycast aim guide + ghost ball + cue stick
    final cue = balls[0];
    if (isAiming && !cue.pocketed) {
      final dirX = math.cos(aimAngle);
      final dirY = math.sin(aimAngle);
      double hitDist = 4.0;
      _PoolBall? hitBall;

      // Check intersection with walls
      if (dirX.abs() > 1e-4) {
        final wallX = dirX > 0 ? (tableHalfW - ballRadius) : (-tableHalfW + ballRadius);
        final tx = (wallX - cue.x) / dirX;
        if (tx > 0 && tx < hitDist) hitDist = tx;
      }
      if (dirY.abs() > 1e-4) {
        final wallY = dirY > 0 ? (tableHalfH - ballRadius) : (-tableHalfH + ballRadius);
        final ty = (wallY - cue.y) / dirY;
        if (ty > 0 && ty < hitDist) hitDist = ty;
      }

      // Check intersection with balls (circle-ray of radius 2*ballRadius)
      final combinedR = ballRadius * 2.0;
      for (final b in balls) {
        if (b.id == 0 || b.pocketed) continue;
        final ocX = cue.x - b.x;
        final ocY = cue.y - b.y;
        final proj = ocX * dirX + ocY * dirY;
        final c = ocX * ocX + ocY * ocY - combinedR * combinedR;
        final disc = proj * proj - c;
        if (disc >= 0) {
          final t = -proj - math.sqrt(disc);
          if (t > 0 && t < hitDist) {
            hitDist = t;
            hitBall = b;
          }
        }
      }

      final startPx = toPx(cue.x, cue.y);
      final endTableX = cue.x + dirX * hitDist;
      final endTableY = cue.y + dirY * hitDist;
      final endPx = toPx(endTableX, endTableY);

      // Dotted aim line
      final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.72);
      final totalPxDist = (endPx - startPx).distance;
      final steps = (totalPxDist / 9.0).floor().clamp(1, 40);
      for (int i = 1; i <= steps; i++) {
        final pt = Offset.lerp(startPx, endPx, i / steps)!;
        canvas.drawCircle(pt, 1.8, dotPaint);
      }

      // Ghost ball & object deflection arrow
      canvas.drawCircle(
        endPx,
        rPx,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: 0.5),
      );
      if (hitBall != null) {
        final obDir = Offset(hitBall.x - endTableX, hitBall.y - endTableY);
        final len = obDir.distance;
        if (len > 1e-4) {
          final obStart = toPx(hitBall.x, hitBall.y);
          final obEnd = toPx(
            hitBall.x + (obDir.dx / len) * 0.42,
            hitBall.y + (obDir.dy / len) * 0.42,
          );
          canvas.drawLine(
            obStart,
            obEnd,
            Paint()
              ..color = activeColor.withValues(alpha: 0.85)
              ..strokeWidth = 2.2,
          );
        }
      }

      // Cue stick behind cue ball
      final pullback = rPx * (1.6 + aimPower * 3.8);
      final stickStart = startPx - Offset(dirX, dirY) * pullback;
      final stickEnd = startPx - Offset(dirX, dirY) * (pullback + w * 0.34);
      canvas.drawLine(
        stickStart,
        stickEnd,
        Paint()
          ..color = const Color(0xFFD4A373)
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        stickStart,
        stickStart - Offset(dirX, dirY) * 6,
        Paint()
          ..color = ArcadeColors.cyan
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // Draw Balls
    for (final b in balls) {
      if (b.pocketed) continue;
      final p = toPx(b.x, b.y);
      canvas.drawCircle(
        p + const Offset(1.5, 2.5),
        rPx,
        Paint()..color = Colors.black.withValues(alpha: 0.4),
      );

      final color = switch (b.group) {
        _PoolBallGroup.cue => const Color(0xFFF7F9FF),
        _PoolBallGroup.cyan => ArcadeColors.cyan,
        _PoolBallGroup.coral => ArcadeColors.coral,
        _PoolBallGroup.eight => const Color(0xFF141824),
      };

      canvas.drawCircle(
        p,
        rPx,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            colors: <Color>[
              Colors.white.withValues(alpha: 0.85),
              color,
            ],
          ).createShader(Rect.fromCircle(center: p, radius: rPx)),
      );

      if (b.group == _PoolBallGroup.coral) {
        // Distinct stripe band on Coral balls for instant visual clarity
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: p, width: rPx * 1.75, height: rPx * 0.55),
            Radius.circular(rPx * 0.25),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.82),
        );
      } else if (b.group == _PoolBallGroup.eight) {
        canvas.drawCircle(p, rPx * 0.45, Paint()..color = Colors.white);
        final tp = TextPainter(
          text: TextSpan(
            text: '8',
            style: TextStyle(
              color: Colors.black,
              fontSize: rPx * 0.72,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
      } else if (b.group == _PoolBallGroup.cue && ballInHand) {
        canvas.drawCircle(
          p,
          rPx * 1.35,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = activeColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PoolTablePainter oldDelegate) => true;
}

// ===========================================================================
// 4. CARROM BOARD (GameId.carrom)
// ===========================================================================

enum _CarromCoinType { cyan, coral, queen, striker }

class _CarromPiece {
  _CarromPiece({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.radius,
    required this.mass,
  });

  final int id;
  final _CarromCoinType type;
  double x;
  double y;
  final double radius;
  final double mass;
  double vx = 0.0;
  double vy = 0.0;
  bool pocketed = false;
}

class _CarromShotPlan {
  const _CarromShotPlan({
    required this.strikerX,
    required this.vx,
    required this.vy,
  });

  final double strikerX;
  final double vx;
  final double vy;
}

class _CarromBotAI {
  static _CarromShotPlan chooseShot({
    required BotDifficulty difficulty,
    required List<_CarromPiece> pieces,
    required List<Offset> pockets,
    required double baselineY,
    required double minBaseX,
    required double maxBaseX,
    required double strikerRadius,
    required double coinRadius,
    required int? queenPendingBy,
    required math.Random rng,
  }) {
    final targets = pieces.where((p) {
      if (p.pocketed) return false;
      if (p.type == _CarromCoinType.coral) return true;
      if (p.type == _CarromCoinType.queen && queenPendingBy == null) {
        return true;
      }
      return false;
    }).toList();

    final validBaseXs = <double>[];
    for (double bx = minBaseX; bx <= maxBaseX + 1e-6; bx += 0.05) {
      bool clear = true;
      for (final p in pieces) {
        if (p.pocketed || p.type == _CarromCoinType.striker) continue;
        if (_hypot(p.x - bx, p.y - baselineY) <
            strikerRadius + coinRadius + 0.008) {
          clear = false;
          break;
        }
      }
      if (clear) validBaseXs.add(bx);
    }
    if (validBaseXs.isEmpty) validBaseXs.add(0.5);

    if (targets.isEmpty) {
      return _CarromShotPlan(strikerX: validBaseXs.first, vx: 0.0, vy: 1.5);
    }

    double bestScore = -1e9;
    double bestSx = validBaseXs[validBaseXs.length ~/ 2];
    double bestAngle = math.pi / 2;
    double bestPower = 1.65;

    for (final sx in validBaseXs) {
      for (final target in targets) {
        for (final pocket in pockets) {
          final px = pocket.dx - target.x;
          final py = pocket.dy - target.y;
          final pDist = _hypot(px, py);
          if (pDist < 1e-4) continue;
          final pnx = px / pDist;
          final pny = py / pDist;

          final ghostX = target.x - pnx * (strikerRadius + coinRadius);
          final ghostY = target.y - pny * (strikerRadius + coinRadius);

          final sxVec = ghostX - sx;
          final syVec = ghostY - baselineY;
          final sDist = _hypot(sxVec, syVec);
          if (sDist < 1e-4) continue;
          final snx = sxVec / sDist;
          final sny = syVec / sDist;

          final dot = snx * pnx + sny * pny;
          if (dot <= 0.16) continue;

          bool blocked = false;
          for (final other in pieces) {
            if (other.pocketed ||
                other.type == _CarromCoinType.striker ||
                other.id == target.id) {
              continue;
            }
            if (_segmentHitsDisc(
                    sx, baselineY, ghostX, ghostY, other.x, other.y, strikerRadius + coinRadius) ||
                _segmentHitsDisc(
                    target.x, target.y, pocket.dx, pocket.dy, other.x, other.y, coinRadius * 2.02)) {
              blocked = true;
              break;
            }
          }

          double score = dot * 110.0 - pDist * 22.0 - sDist * 14.0;
          if (target.type == _CarromCoinType.queen &&
              difficulty != BotDifficulty.easy) {
            score += 20.0;
          }
          if (blocked) score -= 160.0;
          if (difficulty == BotDifficulty.easy) {
            score += _gaussianNoise(rng, 32.0);
          }

          if (score > bestScore) {
            bestScore = score;
            bestSx = sx;
            bestAngle = math.atan2(sny, snx);
            bestPower = (1.35 + (sDist + pDist) * 0.72 / math.max(0.35, dot))
                .clamp(1.25, 2.35);
          }
        }
      }
    }

    final jitter = switch (difficulty) {
      BotDifficulty.easy => _gaussianNoise(rng, 0.16),
      BotDifficulty.hard => _gaussianNoise(rng, 0.048),
      BotDifficulty.superHard => _gaussianNoise(rng, 0.009),
    };
    final a = bestAngle + jitter;
    return _CarromShotPlan(
      strikerX: bestSx,
      vx: math.cos(a) * bestPower,
      vy: math.sin(a) * bestPower,
    );
  }
}

enum _CarromPhase { positionAndAim, moving }

class CarromScreen extends StatefulWidget {
  const CarromScreen({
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
  State<CarromScreen> createState() => _CarromScreenState();
}

class _CarromScreenState extends State<CarromScreen>
    with TickerProviderStateMixin {
  // Square board normalized [0.0, 1.0] x [0.0, 1.0]
  static const double _boardInset = 0.055;
  static const double _pocketInset = 0.092;
  static const double _pocketRadius = 0.044;
  static const double _coinRadius = 0.029;
  static const double _strikerRadius = 0.037;
  static const double _baseMinX = 0.24;
  static const double _baseMaxX = 0.76;
  static const double _p0BaseY = 0.835;
  static const double _p1BaseY = 0.165;

  static const List<Offset> _pockets = <Offset>[
    Offset(_pocketInset, _pocketInset),
    Offset(1.0 - _pocketInset, _pocketInset),
    Offset(_pocketInset, 1.0 - _pocketInset),
    Offset(1.0 - _pocketInset, 1.0 - _pocketInset),
  ];

  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late String _sessionId;
  late List<_CarromPiece> _pieces;
  final List<_CarromPiece> _shotPocketed = <_CarromPiece>[];

  _CarromPhase _phase = _CarromPhase.positionAndAim;
  int _activePlayer = 0;
  int? _queenOwner; // null = unclaimed/on board, 0 or 1 = covered owner
  int? _queenPendingBy; // player who pocketed Queen and must cover it
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _callout = 'Slide striker, then drag back from it to shoot!';

  double _strikerBaseX = 0.5;
  bool _isAiming = false;
  double _aimAngle = -math.pi / 2;
  double _aimPower = 0.0;

  Timer? _clockTimer;
  Timer? _botTimer;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.carrom);
  }

  void _initFromConfig() {
    final cfg = _resolveMatchConfig(
      meta: GameCatalog.byId(GameId.carrom),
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
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'carrom_${DateTime.now().millisecondsSinceEpoch}';
    _activePlayer = 0;
    _queenOwner = null;
    _queenPendingBy = null;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _phase = _CarromPhase.positionAndAim;
    _isAiming = false;
    _aimPower = 0.0;
    _strikerBaseX = 0.5;
    _callout = 'Slide striker along baseline, drag back to shoot!';
    _buildRack();
    _snapStrikerToClearSpot();
  }

  void _buildRack() {
    const d = _coinRadius * 2.04;
    int id = 1;
    final list = <_CarromPiece>[
      _CarromPiece(
        id: 0,
        type: _CarromCoinType.striker,
        x: 0.5,
        y: _p0BaseY,
        radius: _strikerRadius,
        mass: 2.4,
      ),
      // Red Queen dead center
      _CarromPiece(
        id: id++,
        type: _CarromCoinType.queen,
        x: 0.5,
        y: 0.5,
        radius: _coinRadius,
        mass: 1.0,
      ),
    ];

    // Inner ring: 6 alternating coins
    for (int i = 0; i < 6; i++) {
      final a = i * (math.pi / 3) - math.pi / 2;
      list.add(_CarromPiece(
        id: id++,
        type: i.isEven ? _CarromCoinType.cyan : _CarromCoinType.coral,
        x: 0.5 + math.cos(a) * d,
        y: 0.5 + math.sin(a) * d,
        radius: _coinRadius,
        mass: 1.0,
      ));
    }

    // Outer ring: 12 coins (6 Cyan + 6 Coral around hex perimeter -> 9 + 9 total)
    for (int i = 0; i < 12; i++) {
      final side = i ~/ 2;
      final frac = (i % 2) * 0.5;
      final a0 = side * (math.pi / 3) - math.pi / 2;
      final a1 = (side + 1) * (math.pi / 3) - math.pi / 2;
      final p0x = 0.5 + math.cos(a0) * (2 * d);
      final p0y = 0.5 + math.sin(a0) * (2 * d);
      final p1x = 0.5 + math.cos(a1) * (2 * d);
      final p1y = 0.5 + math.sin(a1) * (2 * d);
      list.add(_CarromPiece(
        id: id++,
        type: i.isEven ? _CarromCoinType.cyan : _CarromCoinType.coral,
        x: p0x + (p1x - p0x) * frac,
        y: p0y + (p1y - p0y) * frac,
        radius: _coinRadius,
        mass: 1.0,
      ));
    }

    _pieces = list;
  }

  _CarromPiece get _striker => _pieces[0];

  double get _activeBaselineY => _activePlayer == 0 ? _p0BaseY : _p1BaseY;

  bool _isStrikerClearAt(double x, double y) {
    for (final p in _pieces) {
      if (p.pocketed || p.type == _CarromCoinType.striker) continue;
      if (_hypot(p.x - x, p.y - y) < _strikerRadius + p.radius + 0.004) {
        return false;
      }
    }
    return true;
  }

  void _snapStrikerToClearSpot() {
    final y = _activeBaselineY;
    _striker.y = y;
    _striker.pocketed = false;
    if (_isStrikerClearAt(_strikerBaseX, y)) {
      _striker.x = _strikerBaseX;
      return;
    }
    for (double offset = 0.02; offset <= 0.52; offset += 0.02) {
      final r = (_strikerBaseX + offset).clamp(_baseMinX, _baseMaxX);
      if (_isStrikerClearAt(r, y)) {
        _strikerBaseX = r;
        _striker.x = r;
        return;
      }
      final l = (_strikerBaseX - offset).clamp(_baseMinX, _baseMaxX);
      if (_isStrikerClearAt(l, y)) {
        _strikerBaseX = l;
        _striker.x = l;
        return;
      }
    }
    _striker.x = _strikerBaseX;
  }

  bool get _isBotTurn => _vsBot && _activePlayer == 1;

  String _nameFor(int idx) => _playerDisplayName(
        idx,
        vsBot: _vsBot,
        playerCount: 2,
        names: _playerNames,
        difficulty: _difficulty,
      );

  List<int> get _scores {
    final cyanPocketed = _pieces
        .where((p) => p.type == _CarromCoinType.cyan && p.pocketed)
        .length;
    final coralPocketed = _pieces
        .where((p) => p.type == _CarromCoinType.coral && p.pocketed)
        .length;
    return <int>[
      cyanPocketed + (_queenOwner == 0 ? 3 : 0),
      coralPocketed + (_queenOwner == 1 ? 3 : 0),
    ];
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _scheduleBotShot() {
    _botTimer?.cancel();
    _botTimer = Timer(const Duration(milliseconds: 680), () {
      if (!mounted || _isFinished || !_isBotTurn) return;
      final plan = _CarromBotAI.chooseShot(
        difficulty: _difficulty,
        pieces: _pieces,
        pockets: _pockets,
        baselineY: _p1BaseY,
        minBaseX: _baseMinX,
        maxBaseX: _baseMaxX,
        strikerRadius: _strikerRadius,
        coinRadius: _coinRadius,
        queenPendingBy: _queenPendingBy,
        rng: _rng,
      );
      _strikerBaseX = plan.strikerX;
      _striker.x = plan.strikerX;
      _striker.y = _p1BaseY;
      _striker.pocketed = false;
      _launchStrike(plan.vx, plan.vy);
    });
  }

  void _launchStrike(double vx, double vy) {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    _shotPocketed.clear();
    _striker.vx = vx;
    _striker.vy = vy;
    _isAiming = false;
    _aimPower = 0.0;
    _moveCount++;
    setState(() {
      _phase = _CarromPhase.moving;
      _callout = '${_nameFor(_activePlayer)} strikes...';
    });
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.035);
    _lastTick = elapsed;

    if (_isFinished || _phase != _CarromPhase.moving) return;

    const subSteps = 5;
    final subDt = dt / subSteps;
    bool clacked = false;

    for (int step = 0; step < subSteps; step++) {
      for (final p in _pieces) {
        if (p.pocketed) continue;
        p.x += p.vx * subDt;
        p.y += p.vy * subDt;

        // Powder-dusted wooden board friction
        final spd = _hypot(p.vx, p.vy);
        if (spd > 0) {
          final damp = math.pow(0.32, subDt).toDouble();
          p.vx *= damp;
          p.vy *= damp;
          final decel = 0.14 * subDt;
          if (spd <= decel) {
            p.vx = 0.0;
            p.vy = 0.0;
          } else {
            final f = (spd - decel) / spd;
            p.vx *= f;
            p.vy *= f;
          }
        }

        // Corner pocket check
        bool dropped = false;
        for (final pkt in _pockets) {
          if (_hypot(p.x - pkt.dx, p.y - pkt.dy) < _pocketRadius) {
            p.pocketed = true;
            p.vx = 0.0;
            p.vy = 0.0;
            _shotPocketed.add(p);
            ArcadeAudioService.instance.playSfx(
              p.type == _CarromCoinType.striker
                  ? ArcadeSfx.error
                  : ArcadeSfx.score,
            );
            dropped = true;
            break;
          }
        }
        if (dropped) continue;

        // Inner wood cushion bounce
        final minB = _boardInset + p.radius;
        final maxB = 1.0 - _boardInset - p.radius;
        if (p.x < minB) {
          p.x = minB;
          p.vx = -p.vx * 0.85;
        } else if (p.x > maxB) {
          p.x = maxB;
          p.vx = -p.vx * 0.85;
        }
        if (p.y < minB) {
          p.y = minB;
          p.vy = -p.vy * 0.85;
        } else if (p.y > maxB) {
          p.y = maxB;
          p.vy = -p.vy * 0.85;
        }
      }

      // Piece-to-piece elastic collisions
      for (int i = 0; i < _pieces.length; i++) {
        if (_pieces[i].pocketed) continue;
        for (int j = i + 1; j < _pieces.length; j++) {
          if (_pieces[j].pocketed) continue;
          final a = _pieces[i];
          final b = _pieces[j];
          final ba = _DiscBody(
              x: a.x, y: a.y, radius: a.radius, mass: a.mass, vx: a.vx, vy: a.vy);
          final bb = _DiscBody(
              x: b.x, y: b.y, radius: b.radius, mass: b.mass, vx: b.vx, vy: b.vy);
          final impact = _resolveDiscCollision(ba, bb, restitution: 0.92);
          if (impact > 0.02) {
            a.x = ba.x;
            a.y = ba.y;
            a.vx = ba.vx;
            a.vy = ba.vy;
            b.x = bb.x;
            b.y = bb.y;
            b.vx = bb.vx;
            b.vy = bb.vy;
            if (impact > 0.08) clacked = true;
          }
        }
      }
    }

    if (clacked) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    }

    final anyMoving = _pieces
        .any((p) => !p.pocketed && (p.vx.abs() > 0.004 || p.vy.abs() > 0.004));

    if (mounted) setState(() {});

    if (!anyMoving) {
      _resolveShotEnd();
    }
  }

  void _returnPieceToCenter(_CarromPiece piece) {
    piece.pocketed = false;
    piece.vx = 0.0;
    piece.vy = 0.0;
    // Find non-overlapping spot near center (0.5, 0.5)
    for (double r = 0.0; r < 0.25; r += 0.025) {
      final count = r == 0 ? 1 : 8;
      for (int i = 0; i < count; i++) {
        final a = i * (2 * math.pi / count);
        final cx = 0.5 + math.cos(a) * r;
        final cy = 0.5 + math.sin(a) * r;
        bool ok = true;
        for (final other in _pieces) {
          if (other.id == piece.id ||
              other.pocketed ||
              other.type == _CarromCoinType.striker) {
            continue;
          }
          if (_hypot(other.x - cx, other.y - cy) <
              piece.radius + other.radius + 0.004) {
            ok = false;
            break;
          }
        }
        if (ok) {
          piece.x = cx;
          piece.y = cy;
          return;
        }
      }
    }
    piece.x = 0.5;
    piece.y = 0.5;
  }

  void _resolveShotEnd() {
    final ownType =
        _activePlayer == 0 ? _CarromCoinType.cyan : _CarromCoinType.coral;
    final strikerFouled =
        _shotPocketed.any((p) => p.type == _CarromCoinType.striker);
    final sankOwn = _shotPocketed.any((p) => p.type == ownType);
    final sankQueen =
        _shotPocketed.any((p) => p.type == _CarromCoinType.queen);

    String status = '';

    // Handle Striker Foul
    if (strikerFouled) {
      // Return 1 previously pocketed coin of active player (if any)
      for (final p in _pieces) {
        if (p.type == ownType && p.pocketed) {
          _returnPieceToCenter(p);
          break;
        }
      }
      if (sankQueen || _queenPendingBy == _activePlayer) {
        final q = _pieces.firstWhere((p) => p.type == _CarromCoinType.queen);
        _returnPieceToCenter(q);
        _queenPendingBy = null;
      }
      _activePlayer = 1 - _activePlayer;
      status = 'STRIKER FOUL! Penalty coin returned · ${_nameFor(_activePlayer)}\'s turn';
    } else {
      // Handle Queen + Cover Rule
      if (sankQueen) {
        if (sankOwn) {
          _queenOwner = _activePlayer;
          _queenPendingBy = null;
          status = 'QUEEN COVERED (+3)! ${_nameFor(_activePlayer)} shoots again!';
        } else {
          _queenPendingBy = _activePlayer;
          status = 'QUEEN POCKETED! Sink your coin next shot to cover!';
        }
      } else if (_queenPendingBy == _activePlayer) {
        if (sankOwn) {
          _queenOwner = _activePlayer;
          _queenPendingBy = null;
          status = 'QUEEN COVERED (+3)! ${_nameFor(_activePlayer)} keeps turn!';
        } else {
          final q = _pieces.firstWhere((p) => p.type == _CarromCoinType.queen);
          _returnPieceToCenter(q);
          _queenPendingBy = null;
          _activePlayer = 1 - _activePlayer;
          status = 'Queen not covered — returned to center!';
        }
      } else if (sankOwn) {
        status = '${_nameFor(_activePlayer)} sinks coin · Shoot again!';
      } else {
        _activePlayer = 1 - _activePlayer;
        status = '${_nameFor(_activePlayer)}\'s turn';
      }
    }

    // Check board clear win
    final p0Left = _pieces
        .where((p) => p.type == _CarromCoinType.cyan && !p.pocketed)
        .length;
    final p1Left = _pieces
        .where((p) => p.type == _CarromCoinType.coral && !p.pocketed)
        .length;

    if (p0Left == 0 || p1Left == 0) {
      final winner = p0Left == 0 ? 0 : 1;
      if (_queenPendingBy == winner) {
        _queenOwner = winner;
        _queenPendingBy = null;
      }
      _finishMatch(winner);
      return;
    }

    setState(() {
      _phase = _CarromPhase.positionAndAim;
      _callout = status;
      _strikerBaseX = 0.5;
      _snapStrikerToClearSpot();
    });

    if (_isBotTurn) _scheduleBotShot();
  }

  Future<void> _finishMatch(int winner) async {
    _botTimer?.cancel();
    _isFinished = true;
    _winnerIndex = winner;
    final finalScores = _scores;
    _victorySummary =
        '${_nameFor(winner)} clears all coins! (${finalScores[0]}–${finalScores[1]})';

    ArcadeAudioService.instance.playSfx(
      (winner == 0 || !_vsBot) ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.carrom,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: finalScores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );

    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  Offset _pxToBoard(Offset px, Size size) {
    return Offset(
      (px.dx / size.width).clamp(0.0, 1.0),
      (px.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _onPanStart(DragStartDetails d, Size size) {
    if (_isFinished || _isBotTurn || _phase != _CarromPhase.positionAndAim) {
      return;
    }
    if (!_isStrikerClearAt(_striker.x, _striker.y)) return;
    final pos = _pxToBoard(d.localPosition, size);
    setState(() {
      _isAiming = true;
      _updateAim(pos);
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (!_isAiming || _phase != _CarromPhase.positionAndAim) return;
    final pos = _pxToBoard(d.localPosition, size);
    setState(() => _updateAim(pos));
  }

  void _updateAim(Offset pull) {
    final dx = _striker.x - pull.dx;
    final dy = _striker.y - pull.dy;
    final dist = _hypot(dx, dy);
    if (dist > 0.03) {
      _aimAngle = math.atan2(dy, dx);
      _aimPower = ((dist - 0.03) / 0.25).clamp(0.0, 1.0);
    } else {
      _aimPower = 0.0;
    }
  }

  void _onPanEnd(DragEndDetails _) {
    if (!_isAiming || _phase != _CarromPhase.positionAndAim) return;
    if (_aimPower < 0.06) {
      setState(() {
        _isAiming = false;
        _aimPower = 0.0;
      });
      return;
    }
    final speed = 0.85 + _aimPower * 1.65;
    _launchStrike(math.cos(_aimAngle) * speed, math.sin(_aimAngle) * speed);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.carrom);
    final queenBadge = _queenOwner != null
        ? ' · Queen: P${_queenOwner! + 1}'
        : _queenPendingBy != null
            ? ' · Cover Queen!'
            : '';

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _nextDifficulty,
      statusBanner: '$_callout$queenBadge',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () {
        setState(() {
          _vsBot = !_vsBot;
          _resetMatch();
        });
      },
      onRestart: () => setState(_resetMatch),
      onBack: () => Navigator.of(context).pop(),
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _buildBoard(),
    );
  }

  Widget _buildBoard() {
    final strikerClear = _isStrikerClearAt(_striker.x, _striker.y);
    final sliderEnabled =
        !_isFinished && !_isBotTurn && _phase == _CarromPhase.positionAndAim;

    return Column(
      children: <Widget>[
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1.0,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  return GestureDetector(
                    onPanStart: (d) => _onPanStart(d, size),
                    onPanUpdate: (d) => _onPanUpdate(d, size),
                    onPanEnd: _onPanEnd,
                    child: CustomPaint(
                      size: size,
                      painter: _CarromBoardPainter(
                        pieces: _pieces,
                        pockets: _pockets,
                        boardInset: _boardInset,
                        pocketRadius: _pocketRadius,
                        baseMinX: _baseMinX,
                        baseMaxX: _baseMaxX,
                        p0BaseY: _p0BaseY,
                        p1BaseY: _p1BaseY,
                        activePlayer: _activePlayer,
                        strikerClear: strikerClear,
                        isAiming: _isAiming && _aimPower > 0.05,
                        aimAngle: _aimAngle,
                        aimPower: _aimPower,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ArcadeColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Text(
                'STRIKER',
                style: TextStyle(
                  color: strikerClear
                      ? ArcadeColors.playerColor(_activePlayer)
                      : ArcadeColors.coral,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                  ),
                  child: Slider(
                    value: _strikerBaseX.clamp(_baseMinX, _baseMaxX),
                    min: _baseMinX,
                    max: _baseMaxX,
                    activeColor: ArcadeColors.playerColor(_activePlayer),
                    onChanged: sliderEnabled
                        ? (v) {
                            setState(() {
                              _strikerBaseX = v;
                              _striker.x = v;
                              _striker.y = _activeBaselineY;
                            });
                          }
                        : null,
                  ),
                ),
              ),
              Text(
                _isAiming ? '${(_aimPower * 100).round()}%' : (strikerClear ? 'READY' : 'BLOCKED'),
                style: TextStyle(
                  color: strikerClear ? ArcadeColors.emerald : ArcadeColors.coral,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CarromBoardPainter extends CustomPainter {
  _CarromBoardPainter({
    required this.pieces,
    required this.pockets,
    required this.boardInset,
    required this.pocketRadius,
    required this.baseMinX,
    required this.baseMaxX,
    required this.p0BaseY,
    required this.p1BaseY,
    required this.activePlayer,
    required this.strikerClear,
    required this.isAiming,
    required this.aimAngle,
    required this.aimPower,
  });

  final List<_CarromPiece> pieces;
  final List<Offset> pockets;
  final double boardInset;
  final double pocketRadius;
  final double baseMinX;
  final double baseMaxX;
  final double p0BaseY;
  final double p1BaseY;
  final int activePlayer;
  final bool strikerClear;
  final bool isAiming;
  final double aimAngle;
  final double aimPower;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    Offset px(double x, double y) => Offset(x * s, y * s);

    // Outer wooden frame
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF4A2C1D), Color(0xFF2D190F)],
        ).createShader(Offset.zero & size),
    );

    // Playing surface
    final inner = Rect.fromLTWH(
      boardInset * s,
      boardInset * s,
      (1.0 - 2 * boardInset) * s,
      (1.0 - 2 * boardInset) * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, const Radius.circular(12)),
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFF1A2238), Color(0xFF101627)],
        ).createShader(inner),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = ArcadeColors.amber.withValues(alpha: 0.45),
    );

    // Ornate Center Circle & Star
    final center = px(0.5, 0.5);
    final outerCircleR = 0.165 * s;
    final innerCircleR = 0.036 * s;
    final decorPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = ArcadeColors.amber.withValues(alpha: 0.45);
    canvas.drawCircle(center, outerCircleR, decorPaint);
    canvas.drawCircle(center, outerCircleR * 0.86, decorPaint..strokeWidth = 1.0);
    canvas.drawCircle(
      center,
      innerCircleR,
      Paint()..color = ArcadeColors.coral.withValues(alpha: 0.25),
    );
    canvas.drawCircle(center, innerCircleR, decorPaint);

    // 8-pointed ornate star inside center circle
    final starPath = Path();
    for (int i = 0; i < 16; i++) {
      final a = i * (math.pi / 8);
      final r = i.isEven ? outerCircleR * 0.84 : outerCircleR * 0.36;
      final pt = center + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        starPath.moveTo(pt.dx, pt.dy);
      } else {
        starPath.lineTo(pt.dx, pt.dy);
      }
    }
    starPath.close();
    canvas.drawPath(
      starPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = ArcadeColors.amber.withValues(alpha: 0.28),
    );

    // 4 Diagonal arrow lines pointing toward corner pockets
    final arrowLinePaint = Paint()
      ..color = ArcadeColors.textSecondary.withValues(alpha: 0.28)
      ..strokeWidth = 1.4;
    for (final pkt in pockets) {
      final dir = (Offset(pkt.dx, pkt.dy) - const Offset(0.5, 0.5));
      final len = dir.distance;
      final ux = dir.dx / len;
      final uy = dir.dy / len;
      final start = px(0.5 + ux * 0.20, 0.5 + uy * 0.20);
      final end = px(pkt.dx - ux * 0.08, pkt.dy - uy * 0.08);
      canvas.drawLine(start, end, arrowLinePaint);
    }

    // Top & Bottom Baselines + Red/Amber end circles
    _drawBaseline(canvas, s, p0BaseY, activePlayer == 0);
    _drawBaseline(canvas, s, p1BaseY, activePlayer == 1);

    // 4 Corner Pockets
    final pR = pocketRadius * s;
    for (final pkt in pockets) {
      final c = px(pkt.dx, pkt.dy);
      canvas.drawCircle(c, pR * 1.08, Paint()..color = const Color(0xFF28160F));
      canvas.drawCircle(c, pR * 0.90, Paint()..color = const Color(0xFF05070D));
    }

    // Aiming line from Striker
    final striker = pieces[0];
    if (isAiming && !striker.pocketed) {
      final sp = px(striker.x, striker.y);
      final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
      final rayEnd = sp + dir * (s * (0.20 + aimPower * 0.35));
      for (int i = 1; i <= 14; i++) {
        final pt = Offset.lerp(sp, rayEnd, i / 14.0)!;
        canvas.drawCircle(
          pt,
          2.0,
          Paint()..color = ArcadeColors.amber.withValues(alpha: 0.78),
        );
      }
      // Power halo around striker
      canvas.drawCircle(
        sp,
        striker.radius * s * (1.2 + aimPower * 0.65),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = (aimPower > 0.75 ? ArcadeColors.coral : ArcadeColors.amber)
              .withValues(alpha: 0.65),
      );
    }

    // Coins & Striker
    for (final piece in pieces) {
      if (piece.pocketed) continue;
      final c = px(piece.x, piece.y);
      final r = piece.radius * s;

      canvas.drawCircle(
        c + const Offset(1.5, 2.5),
        r,
        Paint()..color = Colors.black.withValues(alpha: 0.42),
      );

      final fillColor = switch (piece.type) {
        _CarromCoinType.cyan => const Color(0xFFBCEFFF),
        _CarromCoinType.coral => const Color(0xFF3A1B27),
        _CarromCoinType.queen => ArcadeColors.coral,
        _CarromCoinType.striker => ArcadeColors.amber,
      };
      final ringColor = switch (piece.type) {
        _CarromCoinType.cyan => ArcadeColors.cyan,
        _CarromCoinType.coral => ArcadeColors.coral,
        _CarromCoinType.queen => ArcadeColors.amber,
        _CarromCoinType.striker =>
          strikerClear ? Colors.white : ArcadeColors.coral,
      };

      canvas.drawCircle(c, r, Paint()..color = fillColor);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = piece.type == _CarromCoinType.striker ? 2.4 : 1.6
          ..color = ringColor,
      );
      canvas.drawCircle(
        c,
        r * 0.52,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = ringColor.withValues(alpha: 0.75),
      );
    }
  }

  void _drawBaseline(Canvas canvas, double s, double yNorm, bool active) {
    final y = yNorm * s;
    final x1 = baseMinX * s;
    final x2 = baseMaxX * s;
    final halfBand = 0.022 * s;
    final linePaint = Paint()
      ..color = active
          ? ArcadeColors.amber.withValues(alpha: 0.7)
          : ArcadeColors.textMuted.withValues(alpha: 0.4)
      ..strokeWidth = active ? 1.8 : 1.2;

    canvas.drawLine(Offset(x1, y - halfBand), Offset(x2, y - halfBand), linePaint);
    canvas.drawLine(Offset(x1, y + halfBand), Offset(x2, y + halfBand), linePaint);

    final endColor = active ? ArcadeColors.coral : ArcadeColors.coral.withValues(alpha: 0.4);
    canvas.drawCircle(Offset(x1, y), halfBand * 0.85, Paint()..color = endColor);
    canvas.drawCircle(Offset(x2, y), halfBand * 0.85, Paint()..color = endColor);
  }

  @override
  bool shouldRepaint(covariant _CarromBoardPainter oldDelegate) => true;
}
