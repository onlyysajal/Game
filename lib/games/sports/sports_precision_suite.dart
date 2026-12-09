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

// ---------------------------------------------------------------------------
// Shared Match Setup & Physics Helpers
// ---------------------------------------------------------------------------

double hypot(num a, num b) => math.sqrt(a * a + b * b);

class _ResolvedConfig {
  const _ResolvedConfig({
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

_ResolvedConfig _resolveSportsConfig({
  required GameMeta meta,
  required AppCacheController cache,
  CachedGameState? snapshot,
  GameLaunchConfig? launchConfig,
}) {
  final defaultCount = meta.minPlayers.clamp(2, meta.maxPlayers);
  if (launchConfig != null) {
    return _ResolvedConfig(
      vsBot: meta.supportsBot && launchConfig.vsBot,
      playerCount: launchConfig.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames: launchConfig.playerNames,
      difficulty: launchConfig.difficulty,
    );
  }
  if (snapshot != null && !snapshot.isFinished) {
    return _ResolvedConfig(
      vsBot: meta.supportsBot && snapshot.vsBot,
      playerCount: snapshot.playerCount.clamp(meta.minPlayers, meta.maxPlayers),
      playerNames:
          snapshot.playerNames.isNotEmpty ? snapshot.playerNames : cache.playerNames,
      difficulty: snapshot.difficulty,
    );
  }
  return _ResolvedConfig(
    vsBot: meta.supportsBot && (snapshot?.vsBot ?? false),
    playerCount: defaultCount,
    playerNames: cache.playerNames,
    difficulty: cache.difficultyFor(meta.id),
  );
}

String _displayName(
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

double _normalizeAngle(double a) {
  var res = a % (2 * math.pi);
  if (res > math.pi) res -= 2 * math.pi;
  if (res < -math.pi) res += 2 * math.pi;
  return res;
}

// ===========================================================================
// 1. DARTS 301 / 3-DART TARGET (GameId.darts)
// ===========================================================================

enum _DartsMode { countdown301, targetScore }

enum _DartsAimPhase { aimX, aimY, flying }

class _DartHit {
  const _DartHit({
    required this.nx,
    required this.ny,
    required this.points,
    required this.label,
    required this.isDouble,
    required this.playerIndex,
  });

  final double nx;
  final double ny;
  final int points;
  final String label;
  final bool isDouble;
  final int playerIndex;
}

class _DartsLogic {
  static const List<int> sectorOrder = <int>[
    20, 1, 18, 4, 13, 6, 10, 15, 2, 17,
    3, 19, 7, 16, 8, 11, 14, 9, 12, 5,
  ];

  static _DartHit evaluateThrow(double nx, double ny, int playerIndex) {
    final r = hypot(nx, ny);
    if (r <= 0.058) {
      return _DartHit(
        nx: nx,
        ny: ny,
        points: 50,
        label: 'BULL 50',
        isDouble: true,
        playerIndex: playerIndex,
      );
    }
    if (r <= 0.130) {
      return _DartHit(
        nx: nx,
        ny: ny,
        points: 25,
        label: 'OUTER 25',
        isDouble: false,
        playerIndex: playerIndex,
      );
    }
    if (r > 0.860) {
      return _DartHit(
        nx: nx,
        ny: ny,
        points: 0,
        label: 'MISS',
        isDouble: false,
        playerIndex: playerIndex,
      );
    }

    final theta = math.atan2(ny, nx);
    const step = math.pi / 10;
    final raw = (theta + math.pi / 2 + step / 2) % (2 * math.pi);
    final wrapped = raw < 0 ? raw + 2 * math.pi : raw;
    final idx = (wrapped / step).floor() % 20;
    final base = sectorOrder[idx];

    if (r >= 0.440 && r <= 0.515) {
      return _DartHit(
        nx: nx,
        ny: ny,
        points: base * 3,
        label: 'T$base (+${base * 3})',
        isDouble: false,
        playerIndex: playerIndex,
      );
    }
    if (r >= 0.785 && r <= 0.860) {
      return _DartHit(
        nx: nx,
        ny: ny,
        points: base * 2,
        label: 'D$base (+${base * 2})',
        isDouble: true,
        playerIndex: playerIndex,
      );
    }
    return _DartHit(
      nx: nx,
      ny: ny,
      points: base,
      label: '$base',
      isDouble: false,
      playerIndex: playerIndex,
    );
  }

  static Offset sectorTargetNormalized(int value, {double radius = 0.478}) {
    final idx = sectorOrder.indexOf(value);
    if (idx < 0) return Offset.zero;
    final angle = -math.pi / 2 + idx * (math.pi / 10);
    return Offset(math.cos(angle) * radius, math.sin(angle) * radius);
  }

  static Offset chooseBotTarget({
    required math.Random rng,
    required BotDifficulty difficulty,
    required _DartsMode mode,
    required int remaining,
  }) {
    Offset aim = const Offset(0, -0.478); // T20 default
    if (mode == _DartsMode.countdown301) {
      if (difficulty == BotDifficulty.easy) {
        aim = rng.nextBool()
            ? const Offset(0, -0.32)
            : const Offset(0, 0);
      } else {
        if (remaining == 50) {
          aim = Offset.zero;
        } else if (remaining == 25) {
          aim = const Offset(0.08, 0);
        } else if (remaining <= 20) {
          aim = sectorTargetNormalized(remaining, radius: 0.30);
        } else if (remaining <= 40 && remaining.isEven) {
          aim = sectorTargetNormalized(remaining ~/ 2, radius: 0.822);
        } else if (remaining <= 60 && remaining % 3 == 0) {
          aim = sectorTargetNormalized(remaining ~/ 3, radius: 0.478);
        } else {
          aim = sectorTargetNormalized(20, radius: 0.478);
        }
      }
    } else if (difficulty == BotDifficulty.easy) {
      aim = rng.nextBool()
          ? sectorTargetNormalized(20, radius: 0.30)
          : Offset.zero;
    }

    final sigma = switch (difficulty) {
      BotDifficulty.easy => 0.24,
      BotDifficulty.hard => 0.092,
      BotDifficulty.superHard => 0.032,
    };
    final tx = (aim.dx + _gaussianNoise(rng, sigma)).clamp(-0.94, 0.94);
    final ty = (aim.dy + _gaussianNoise(rng, sigma)).clamp(-0.94, 0.94);
    return Offset(tx, ty);
  }
}

class DartsScreen extends StatefulWidget {
  const DartsScreen({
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
  State<DartsScreen> createState() => _DartsScreenState();
}

class _DartsScreenState extends State<DartsScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  late final AnimationController _flightController;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  _DartsMode _mode = _DartsMode.countdown301;
  _DartsAimPhase _aimPhase = _DartsAimPhase.aimX;

  late List<int> _scores;
  int _turnStartScore = 301;
  int _activePlayer = 0;
  int _dartsLeftInTurn = 3;
  int _round = 1;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _callout = 'Tap to lock X crosshair';

  final List<_DartHit> _turnDarts = <_DartHit>[];
  double _crossTime = 0.0;
  double _crossX = 0.0;
  double _crossY = 0.0;
  double _lockedX = 0.0;
  double _lockedY = 0.0;
  double _flightStartX = 0.0;
  double _flightStartY = 0.95;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const int _max301Rounds = 8;
  static const int _maxTargetRounds = 3;

  @override
  void initState() {
    super.initState();
    _flightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.darts);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.darts),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'darts_${DateTime.now().millisecondsSinceEpoch}';
    final startScore = _mode == _DartsMode.countdown301 ? 301 : 0;
    _scores = List<int>.filled(_playerCount, startScore);
    _turnStartScore = startScore;
    _activePlayer = 0;
    _dartsLeftInTurn = 3;
    _round = 1;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _turnDarts.clear();
    _aimPhase = _DartsAimPhase.aimX;
    _crossTime = 0.0;
    _crossX = 0.0;
    _crossY = 0.0;
    _callout = 'Tap board to lock X aim';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_isFinished) return;
    if (_vsBot && _activePlayer > 0) return;

    final speedMult = switch (_difficulty) {
      BotDifficulty.easy => 2.2,
      BotDifficulty.hard => 2.7,
      BotDifficulty.superHard => 3.3,
    };

    if (_aimPhase == _DartsAimPhase.aimX) {
      setState(() {
        _crossTime += dt * speedMult;
        _crossX = 0.88 * math.sin(_crossTime);
      });
    } else if (_aimPhase == _DartsAimPhase.aimY) {
      setState(() {
        _crossTime += dt * (speedMult * 1.12);
        _crossY = 0.88 * math.sin(_crossTime);
      });
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    _flightController.dispose();
    super.dispose();
  }

  bool get _isBotTurn => _vsBot && _activePlayer > 0;

  void _handleBoardTap() {
    if (_isFinished || _isBotTurn) return;
    if (_aimPhase == _DartsAimPhase.aimX) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _lockedX = _crossX;
        _crossTime = 0.0;
        _crossY = 0.0;
        _aimPhase = _DartsAimPhase.aimY;
        _callout = 'Tap again to lock Y & throw!';
      });
    } else if (_aimPhase == _DartsAimPhase.aimY) {
      _lockedY = _crossY;
      _launchDart(_lockedX, _lockedY);
    }
  }

  Future<void> _launchDart(double tx, double ty) async {
    _lockedX = tx;
    _lockedY = ty;
    _flightStartX = tx * 0.25;
    _flightStartY = 0.98;
    _aimPhase = _DartsAimPhase.flying;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});

    await _flightController.forward(from: 0);
    if (!mounted || _isFinished) return;

    final hit = _DartsLogic.evaluateThrow(tx, ty, _activePlayer);
    _moveCount++;
    _turnDarts.add(hit);
    _dartsLeftInTurn--;

    bool busted = false;
    bool won301 = false;

    if (_mode == _DartsMode.countdown301) {
      final candidate = _scores[_activePlayer] - hit.points;
      if (candidate < 0) {
        busted = true;
        _scores[_activePlayer] = _turnStartScore;
        _callout = 'BUST! Score reverted to $_turnStartScore';
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      } else {
        _scores[_activePlayer] = candidate;
        _callout = '${hit.label}  (${candidate} left)';
        if (candidate == 0) {
          won301 = true;
        }
      }
    } else {
      _scores[_activePlayer] += hit.points;
      _callout = hit.points > 0 ? '${hit.label}!' : 'MISS!';
    }

    if (!busted && hit.points >= 25) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    } else if (!busted && hit.points == 0) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    if (won301) {
      await _finishMatch(winner: _activePlayer);
      return;
    }

    if (busted || _dartsLeftInTurn <= 0) {
      setState(() {});
      await Future<void>.delayed(const Duration(milliseconds: 520));
      if (!mounted || _isFinished) return;
      await _advanceTurn();
    } else {
      setState(() {
        _aimPhase = _DartsAimPhase.aimX;
        _crossTime = 0.0;
      });
      _maybeScheduleBotThrow();
    }
  }

  Future<void> _advanceTurn() async {
    final nextPlayer = (_activePlayer + 1) % _playerCount;
    var nextRound = _round;
    if (nextPlayer == 0) {
      nextRound++;
    }
    final maxRounds =
        _mode == _DartsMode.countdown301 ? _max301Rounds : _maxTargetRounds;
    if (nextRound > maxRounds) {
      int? winner;
      if (_mode == _DartsMode.countdown301) {
        final best = _scores.reduce(math.min);
        final tied = _scores.where((s) => s == best).length > 1;
        winner = tied ? null : _scores.indexOf(best);
      } else {
        final best = _scores.reduce(math.max);
        final tied = _scores.where((s) => s == best).length > 1;
        winner = tied ? null : _scores.indexOf(best);
      }
      await _finishMatch(winner: winner);
      return;
    }

    setState(() {
      _activePlayer = nextPlayer;
      _round = nextRound;
      _dartsLeftInTurn = 3;
      _turnStartScore = _scores[_activePlayer];
      _turnDarts.clear();
      _aimPhase = _DartsAimPhase.aimX;
      _crossTime = 0.0;
      _callout = _isBotTurn
          ? '${_displayName(_activePlayer, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} aiming...'
          : 'Tap board to lock X aim';
    });
    _maybeScheduleBotThrow();
  }

  void _maybeScheduleBotThrow() {
    _botTimer?.cancel();
    if (!_isBotTurn || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _isFinished || !_isBotTurn) return;
      final target = _DartsLogic.chooseBotTarget(
        rng: _rng,
        difficulty: _difficulty,
        mode: _mode,
        remaining: _scores[_activePlayer],
      );
      _launchDart(target.dx, target.dy);
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final recordedScores = _mode == _DartsMode.countdown301
        ? List<int>.generate(_playerCount, (i) => 301 - _scores[i])
        : List<int>.from(_scores);

    final summary = winner == null
        ? 'Draw match! Tight throwing all around.'
        : _mode == _DartsMode.countdown301 && _scores[winner] == 0
            ? '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} checked out 301!'
            : '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} wins with ${recordedScores[winner]} pts!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.darts,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: recordedScores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.darts);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final maxRounds =
        _mode == _DartsMode.countdown301 ? _max301Rounds : _maxTargetRounds;

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: _mode == _DartsMode.countdown301 ? 'rem' : 'pts',
      statusBanner:
          'Round $_round/$maxRounds · $_dartsLeftInTurn darts left · $_callout',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onChangePlayerCount: (count) => setState(() {
        _playerCount = count;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      extraControl: GestureDetector(
        onTap: () {
          ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
          setState(() {
            _mode = _mode == _DartsMode.countdown301
                ? _DartsMode.targetScore
                : _DartsMode.countdown301;
            _resetMatchState();
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: ArcadeColors.amber.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: ArcadeColors.amber.withValues(alpha: 0.5)),
          ),
          child: Text(
            _mode == _DartsMode.countdown301 ? 'Mode: 301' : 'Mode: 3-Dart',
            style: const TextStyle(
              color: ArcadeColors.amber,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      board: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: GestureDetector(
                  onTap: _handleBoardTap,
                  child: Container(
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.35),
                        width: 2,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.16),
                          blurRadius: 24,
                        ),
                      ],
                    ),
                    child: AnimatedBuilder(
                      animation: _flightController,
                      builder: (context, _) {
                        return CustomPaint(
                          painter: _DartboardPainter(
                            turnDarts: _turnDarts,
                            aimPhase: _aimPhase,
                            crossX: _crossX,
                            crossY: _crossY,
                            lockedX: _lockedX,
                            lockedY: _lockedY,
                            flightProgress: _flightController.value,
                            flightStartX: _flightStartX,
                            flightStartY: _flightStartY,
                            activeColor: activeColor,
                            showCrosshair: !_isBotTurn && !_isFinished,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Icon(
                    Icons.gps_fixed_rounded,
                    size: 18,
                    color: i < _dartsLeftInTurn
                        ? activeColor
                        : ArcadeColors.textMuted.withValues(alpha: 0.3),
                  ),
                ),
              const SizedBox(width: 12),
              ArcadeButton(
                label: _aimPhase == _DartsAimPhase.aimX
                    ? 'LOCK X'
                    : _aimPhase == _DartsAimPhase.aimY
                        ? 'THROW!'
                        : 'FLYING...',
                compact: true,
                color: activeColor,
                hapticsEnabled: widget.cache.hapticsEnabled,
                onPressed: (!_isBotTurn &&
                        !_isFinished &&
                        _aimPhase != _DartsAimPhase.flying)
                    ? _handleBoardTap
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DartboardPainter extends CustomPainter {
  _DartboardPainter({
    required this.turnDarts,
    required this.aimPhase,
    required this.crossX,
    required this.crossY,
    required this.lockedX,
    required this.lockedY,
    required this.flightProgress,
    required this.flightStartX,
    required this.flightStartY,
    required this.activeColor,
    required this.showCrosshair,
  });

  final List<_DartHit> turnDarts;
  final _DartsAimPhase aimPhase;
  final double crossX;
  final double crossY;
  final double lockedX;
  final double lockedY;
  final double flightProgress;
  final double flightStartX;
  final double flightStartY;
  final Color activeColor;
  final bool showCrosshair;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.45;
    const step = math.pi / 10;

    // Outer number ring background
    canvas.drawCircle(
      center,
      radius * 1.07,
      Paint()..color = const Color(0xFF0A0F1D),
    );

    for (int i = 0; i < 20; i++) {
      final startAngle = -math.pi / 2 - step / 2 + i * step;
      final isEven = i.isEven;
      final singleColor =
          isEven ? const Color(0xFF101829) : const Color(0xFF1E2942);
      final ringColor = isEven ? ArcadeColors.coral : ArcadeColors.emerald;

      // Double ring
      _drawSectorArc(canvas, center, radius * 0.785, radius * 0.860, startAngle,
          step, ringColor.withValues(alpha: 0.88));
      // Outer single
      _drawSectorArc(canvas, center, radius * 0.515, radius * 0.785, startAngle,
          step, singleColor);
      // Triple ring
      _drawSectorArc(canvas, center, radius * 0.440, radius * 0.515, startAngle,
          step, ringColor.withValues(alpha: 0.92));
      // Inner single
      _drawSectorArc(canvas, center, radius * 0.130, radius * 0.440, startAngle,
          step, singleColor);

      // Radial wire
      final wireEnd = Offset(
        center.dx + math.cos(startAngle) * radius * 0.860,
        center.dy + math.sin(startAngle) * radius * 0.860,
      );
      canvas.drawLine(
        center,
        wireEnd,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.22)
          ..strokeWidth = 1.0,
      );

      // Sector number label
      final numAngle = -math.pi / 2 + i * step;
      final labelPos = Offset(
        center.dx + math.cos(numAngle) * radius * 0.96,
        center.dy + math.sin(numAngle) * radius * 0.96,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${_DartsLogic.sectorOrder[i]}',
          style: TextStyle(
            color: ArcadeColors.textSecondary,
            fontSize: math.max(9.0, radius * 0.10),
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, labelPos - Offset(tp.width / 2, tp.height / 2));
    }

    // Ring wires
    for (final r in <double>[0.130, 0.440, 0.515, 0.785, 0.860]) {
      canvas.drawCircle(
        center,
        radius * r,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
    }

    // Outer & Inner bullseye
    canvas.drawCircle(
      center,
      radius * 0.130,
      Paint()..color = ArcadeColors.emerald,
    );
    canvas.drawCircle(
      center,
      radius * 0.058,
      Paint()..color = ArcadeColors.coral,
    );

    // Embedded turn darts
    for (final dart in turnDarts) {
      final pos = Offset(
        center.dx + dart.nx * radius,
        center.dy + dart.ny * radius,
      );
      final c = ArcadeColors.playerColor(dart.playerIndex);
      canvas.drawCircle(
        pos,
        8,
        Paint()..color = c.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        pos,
        4.5,
        Paint()..color = c,
      );
      canvas.drawCircle(
        pos,
        2.0,
        Paint()..color = Colors.white,
      );
    }

    // Dual-axis crosshair
    if (showCrosshair &&
        (aimPhase == _DartsAimPhase.aimX || aimPhase == _DartsAimPhase.aimY)) {
      final xPos = center.dx +
          (aimPhase == _DartsAimPhase.aimX ? crossX : lockedX) * radius;
      final xPaint = Paint()
        ..color = activeColor.withValues(
          alpha: aimPhase == _DartsAimPhase.aimX ? 0.9 : 0.65,
        )
        ..strokeWidth = aimPhase == _DartsAimPhase.aimX ? 2.4 : 1.6;
      canvas.drawLine(
        Offset(xPos, center.dy - radius * 0.9),
        Offset(xPos, center.dy + radius * 0.9),
        xPaint,
      );

      if (aimPhase == _DartsAimPhase.aimY) {
        final yPos = center.dy + crossY * radius;
        final yPaint = Paint()
          ..color = ArcadeColors.amber.withValues(alpha: 0.92)
          ..strokeWidth = 2.4;
        canvas.drawLine(
          Offset(center.dx - radius * 0.9, yPos),
          Offset(center.dx + radius * 0.9, yPos),
          yPaint,
        );
        canvas.drawCircle(
          Offset(xPos, yPos),
          7,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    // Flying dart animation
    if (aimPhase == _DartsAimPhase.flying) {
      final t = Curves.easeOutCubic.transform(flightProgress);
      final curX = lerpDouble(flightStartX, lockedX, t);
      final curY = lerpDouble(flightStartY, lockedY, t);
      final pos = Offset(center.dx + curX * radius, center.dy + curY * radius);
      final dartScale = 2.4 - 1.4 * t;
      canvas.drawCircle(
        pos,
        5.5 * dartScale,
        Paint()..color = activeColor.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        pos,
        3.2 * dartScale,
        Paint()..color = Colors.white,
      );
    }
  }

  double lerpDouble(double a, double b, double t) => a + (b - a) * t;

  void _drawSectorArc(
    Canvas canvas,
    Offset center,
    double innerR,
    double outerR,
    double startAngle,
    double sweep,
    Color color,
  ) {
    final path = Path()
      ..arcTo(
        Rect.fromCircle(center: center, radius: outerR),
        startAngle,
        sweep,
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: innerR),
        startAngle + sweep,
        -sweep,
        false,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _DartboardPainter oldDelegate) => true;
}

// ===========================================================================
// 2. ARCHERY WIND / TARGET PRACTICE (GameId.targetPractice)
// ===========================================================================

class _StuckArrow {
  const _StuckArrow({
    required this.dx,
    required this.dy,
    required this.playerIndex,
    required this.points,
  });

  final double dx;
  final double dy;
  final int playerIndex;
  final int points;
}

class TargetPracticeScreen extends StatefulWidget {
  const TargetPracticeScreen({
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
  State<TargetPracticeScreen> createState() => _TargetPracticeScreenState();
}

class _TargetPracticeScreenState extends State<TargetPracticeScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late List<int> _scores;
  late List<int> _arrowsThrown;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';

  double _targetPhase = 0.0;
  double _wind = 0.25; // -1.0 (left) .. +1.0 (right)
  String _callout = 'Check wind, drag back from bow & release!';

  // Bow & aim state (normalized 0..1 width, 0..1 height)
  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;
  double _aimAngle = -math.pi / 2;
  double _drawPower = 0.0;

  // Arrow flight
  bool _arrowFlying = false;
  double _arrowX = 0.5;
  double _arrowY = 0.84;
  double _arrowVx = 0.0;
  double _arrowVy = 0.0;
  double _flightElapsed = 0.0;
  double _flightTargetTime = 0.45;
  final List<_StuckArrow> _stuckArrows = <_StuckArrow>[];

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const int _arrowsPerPlayer = 5;
  static const double _targetRadiusNorm = 0.115;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.targetPractice);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.targetPractice),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'archery_${DateTime.now().millisecondsSinceEpoch}';
    _scores = List<int>.filled(_playerCount, 0);
    _arrowsThrown = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _arrowFlying = false;
    _isDragging = false;
    _drawPower = 0.0;
    _stuckArrows.clear();
    _rollWind();
    _callout = 'Drag back from the bow to aim & release!';
  }

  void _rollWind() {
    _wind = (_rng.nextDouble() * 2 - 1) * 0.92;
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Offset _targetCenterAt(double phase) {
    final x = 0.5 + 0.27 * math.sin(phase);
    final y = 0.22 + 0.025 * math.cos(phase * 2.0);
    return Offset(x, y);
  }

  double get _targetSpeed =>
      1.15 + (_arrowsThrown.fold<int>(0, (a, b) => a + b) * 0.05);

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_isFinished) return;

    setState(() {
      _targetPhase += dt * _targetSpeed;
      if (_arrowFlying) {
        _flightElapsed += dt;
        const windAccel = 0.85;
        _arrowVx += _wind * windAccel * dt;
        _arrowX += _arrowVx * dt;
        _arrowY += _arrowVy * dt;

        if (_flightElapsed >= _flightTargetTime) {
          _resolveArrowImpact();
        }
      }
    });
  }

  void _resolveArrowImpact() {
    _arrowFlying = false;
    final target = _targetCenterAt(_targetPhase);
    final dx = _arrowX - target.dx;
    final dy = _arrowY - target.dy;
    final dist = hypot(dx, dy);

    int pts = 0;
    String label = 'MISS!';
    if (dist <= _targetRadiusNorm * 0.20) {
      pts = 10;
      label = 'BULLSEYE +10!';
    } else if (dist <= _targetRadiusNorm * 0.44) {
      pts = 8;
      label = 'INNER +8!';
    } else if (dist <= _targetRadiusNorm * 0.72) {
      pts = 5;
      label = 'MID +5!';
    } else if (dist <= _targetRadiusNorm * 1.02) {
      pts = 3;
      label = 'OUTER +3';
    }

    if (pts > 0) {
      _stuckArrows.add(_StuckArrow(
        dx: dx,
        dy: dy,
        playerIndex: _activePlayer,
        points: pts,
      ));
      if (_stuckArrows.length > 8) _stuckArrows.removeAt(0);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    } else {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    _scores[_activePlayer] += pts;
    _arrowsThrown[_activePlayer]++;
    _moveCount++;
    _callout = label;

    final allDone = _arrowsThrown.every((c) => c >= _arrowsPerPlayer);
    if (allDone) {
      final best = _scores.reduce(math.max);
      final tied = _scores.where((s) => s == best).length > 1;
      _finishMatch(winner: tied ? null : _scores.indexOf(best));
      return;
    }

    _activePlayer = (_activePlayer + 1) % _playerCount;
    _rollWind();
    _maybeScheduleBotShot();
  }

  void _launchArrow(double angle, double power) {
    if (_arrowFlying || _isFinished) return;
    final clampedPower = power.clamp(0.25, 1.0);
    // Target plane distance scales with draw power (0.76 power -> exact target depth ~0.62)
    final travelDist = 0.34 + clampedPower * 0.39;
    final speed = travelDist / _flightTargetTime;
    _arrowX = 0.5;
    _arrowY = 0.84;
    _arrowVx = math.cos(angle) * speed;
    _arrowVy = math.sin(angle) * speed;
    _flightElapsed = 0.0;
    _arrowFlying = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
  }

  void _maybeScheduleBotShot() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer == 0 || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted || _isFinished || _arrowFlying || _activePlayer == 0) return;
      final predictedTarget =
          _targetCenterAt(_targetPhase + _targetSpeed * _flightTargetTime);
      final windCompFactor = switch (_difficulty) {
        BotDifficulty.easy => 0.35,
        BotDifficulty.hard => 0.82,
        BotDifficulty.superHard => 0.98,
      };
      final noiseSigma = switch (_difficulty) {
        BotDifficulty.easy => 0.14,
        BotDifficulty.hard => 0.048,
        BotDifficulty.superHard => 0.014,
      };

      const windAccel = 0.85;
      final windDrift = 0.5 * _wind * windAccel * _flightTargetTime * _flightTargetTime;
      final aimX = predictedTarget.dx -
          windDrift * windCompFactor +
          _gaussianNoise(_rng, noiseSigma);
      final aimY = predictedTarget.dy + _gaussianNoise(_rng, noiseSigma * 0.7);

      final dx = aimX - 0.5;
      final dy = aimY - 0.84;
      final angle = math.atan2(dy, dx);
      final dist = hypot(dx, dy);
      final power = ((dist - 0.34) / 0.39).clamp(0.25, 1.0);
      _launchArrow(angle, power);
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Tie match at ${_scores[0]} pts!'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} wins with ${_scores[winner]} pts!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.targetPractice,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.targetPractice);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer > 0;
    final arrowsLeft = _arrowsPerPlayer - _arrowsThrown[_activePlayer];

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: 'pts',
      statusBanner:
          '$arrowsLeft arrows left · Wind ${(_wind * 12).abs().toStringAsFixed(1)} mph ${_wind >= 0 ? "→" : "←"} · $_callout',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onChangePlayerCount: (c) => setState(() {
        _playerCount = c;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: LayoutBuilder(
        builder: (context, constraints) {
          return Center(
            child: AspectRatio(
              aspectRatio: 0.78,
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth;
                  final h = box.maxHeight;
                  return GestureDetector(
                    onPanStart: (!isBotTurn && !_arrowFlying && !_isFinished)
                        ? (d) {
                            setState(() {
                              _isDragging = true;
                              _dragStart = d.localPosition;
                              _dragCurrent = d.localPosition;
                              _drawPower = 0.0;
                            });
                          }
                        : null,
                    onPanUpdate: _isDragging
                        ? (d) {
                            setState(() {
                              _dragCurrent = d.localPosition;
                              final pull = _dragCurrent - _dragStart;
                              final dist = pull.distance;
                              _drawPower = (dist / (h * 0.24)).clamp(0.0, 1.0);
                              if (dist > 6) {
                                final aimVec = Offset(-pull.dx, -pull.dy);
                                var ang = math.atan2(aimVec.dy, aimVec.dx);
                                if (ang > -0.22 || ang < -math.pi + 0.22) {
                                  ang = ang.abs() < math.pi / 2
                                      ? -0.22
                                      : -math.pi + 0.22;
                                }
                                _aimAngle = ang;
                              }
                            });
                          }
                        : null,
                    onPanEnd: _isDragging
                        ? (_) {
                            final shouldFire = _drawPower >= 0.22;
                            final ang = _aimAngle;
                            final pow = _drawPower;
                            setState(() {
                              _isDragging = false;
                              _drawPower = 0.0;
                            });
                            if (shouldFire) {
                              _launchArrow(ang, pow);
                            }
                          }
                        : null,
                    child: Container(
                      decoration: BoxDecoration(
                        color: ArcadeColors.bgBoard,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: activeColor.withValues(alpha: 0.35),
                          width: 1.8,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: CustomPaint(
                          size: Size(w, h),
                          painter: _ArcheryPainter(
                            targetCenter: _targetCenterAt(_targetPhase),
                            targetRadiusNorm: _targetRadiusNorm,
                            wind: _wind,
                            stuckArrows: _stuckArrows,
                            isDragging: _isDragging,
                            aimAngle: _aimAngle,
                            drawPower: _drawPower,
                            arrowFlying: _arrowFlying,
                            arrowPos: Offset(_arrowX, _arrowY),
                            flightProgress:
                                (_flightElapsed / _flightTargetTime).clamp(0.0, 1.0),
                            activeColor: activeColor,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ArcheryPainter extends CustomPainter {
  _ArcheryPainter({
    required this.targetCenter,
    required this.targetRadiusNorm,
    required this.wind,
    required this.stuckArrows,
    required this.isDragging,
    required this.aimAngle,
    required this.drawPower,
    required this.arrowFlying,
    required this.arrowPos,
    required this.flightProgress,
    required this.activeColor,
  });

  final Offset targetCenter;
  final double targetRadiusNorm;
  final double wind;
  final List<_StuckArrow> stuckArrows;
  final bool isDragging;
  final double aimAngle;
  final double drawPower;
  final bool arrowFlying;
  final Offset arrowPos;
  final double flightProgress;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final minDim = math.min(w, h);

    // Range distance lines
    for (int i = 1; i <= 4; i++) {
      final y = h * (0.18 + i * 0.16);
      canvas.drawLine(
        Offset(16, y),
        Offset(w - 16, y),
        Paint()
          ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.25)
          ..strokeWidth = 1,
      );
    }

    // Wind indicator bar at top
    final windBarCenter = Offset(w / 2, 22);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: windBarCenter, width: w * 0.56, height: 22),
        const Radius.circular(11),
      ),
      Paint()..color = ArcadeColors.bgElevated.withValues(alpha: 0.9),
    );
    final windLen = wind * (w * 0.22);
    final windColor =
        wind.abs() > 0.6 ? ArcadeColors.coral : ArcadeColors.cyan;
    canvas.drawLine(
      windBarCenter,
      windBarCenter + Offset(windLen, 0),
      Paint()
        ..color = windColor
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
    if (windLen.abs() > 4) {
      final dir = windLen.sign;
      final tip = windBarCenter + Offset(windLen, 0);
      canvas.drawLine(
        tip,
        tip + Offset(-6 * dir, -4),
        Paint()
          ..color = windColor
          ..strokeWidth = 2.4,
      );
      canvas.drawLine(
        tip,
        tip + Offset(-6 * dir, 4),
        Paint()
          ..color = windColor
          ..strokeWidth = 2.4,
      );
    }

    // Moving Target
    final tPos = Offset(targetCenter.dx * w, targetCenter.dy * h);
    final tR = targetRadiusNorm * minDim;
    // Target rail
    canvas.drawLine(
      Offset(w * 0.16, tPos.dy),
      Offset(w * 0.84, tPos.dy),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 3,
    );

    final ringColors = <Color>[
      Colors.white.withValues(alpha: 0.85),
      ArcadeColors.cyan,
      ArcadeColors.coral,
      ArcadeColors.amber,
    ];
    final ringRadii = <double>[1.0, 0.72, 0.44, 0.20];
    for (int i = 0; i < 4; i++) {
      canvas.drawCircle(tPos, tR * ringRadii[i], Paint()..color = ringColors[i]);
    }

    // Stuck arrows
    for (final a in stuckArrows) {
      final pos = Offset(tPos.dx + a.dx * w, tPos.dy + a.dy * h);
      final c = ArcadeColors.playerColor(a.playerIndex);
      canvas.drawCircle(pos, 4.5, Paint()..color = c);
      canvas.drawCircle(pos, 2.0, Paint()..color = Colors.white);
    }

    // Bow at bottom
    final bowCenter = Offset(w * 0.5, h * 0.84);
    final bowW = minDim * 0.16;
    final pullBack = isDragging ? drawPower * 28.0 : 0.0;
    final stringMid = bowCenter +
        Offset(
          -math.cos(aimAngle) * pullBack,
          -math.sin(aimAngle) * pullBack,
        );

    // Bow limbs
    canvas.drawArc(
      Rect.fromCenter(center: bowCenter, width: bowW * 1.4, height: bowW * 0.7),
      math.pi * 1.08,
      math.pi * 0.84,
      false,
      Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    // Bowstring
    final leftTip = bowCenter + Offset(-bowW * 0.65, 2);
    final rightTip = bowCenter + Offset(bowW * 0.65, 2);
    final stringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.8)
      ..strokeWidth = 1.6;
    canvas.drawLine(leftTip, stringMid, stringPaint);
    canvas.drawLine(stringMid, rightTip, stringPaint);

    // Aim preview & power bar
    if (isDragging && drawPower > 0.08) {
      for (int i = 1; i <= 5; i++) {
        final d = i * minDim * 0.055 * (0.5 + 0.5 * drawPower);
        final dot = bowCenter + Offset(math.cos(aimAngle) * d, math.sin(aimAngle) * d);
        canvas.drawCircle(
          dot,
          2.6,
          Paint()..color = activeColor.withValues(alpha: 0.85 - i * 0.13),
        );
      }
      // Power meter pill
      final barRect = Rect.fromLTWH(w * 0.5 - 48, h * 0.92, 96, 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(barRect, const Radius.circular(4)),
        Paint()..color = ArcadeColors.bgElevated,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.5 - 48, h * 0.92, 96 * drawPower, 8),
          const Radius.circular(4),
        ),
        Paint()
          ..color = drawPower > 0.68 && drawPower < 0.84
              ? ArcadeColors.emerald
              : activeColor,
      );
    }

    // Flying arrow
    if (arrowFlying) {
      final aPos = Offset(arrowPos.dx * w, arrowPos.dy * h);
      final scale = 1.15 - 0.55 * flightProgress;
      canvas.drawCircle(
        aPos,
        7 * scale,
        Paint()..color = activeColor.withValues(alpha: 0.35),
      );
      canvas.drawCircle(aPos, 3.6 * scale, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _ArcheryPainter oldDelegate) => true;
}

// ===========================================================================
// 3. ICE CURLING (GameId.curling)
// ===========================================================================

class _CurlingStone {
  _CurlingStone({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.curlDir,
    required this.playerIndex,
  });

  double x;
  double y;
  double vx;
  double vy;
  int curlDir; // -1 left, 0 straight, +1 right
  int playerIndex;
  bool outOfPlay = false;

  double get speed => hypot(vx, vy);
}

class CurlingScreen extends StatefulWidget {
  const CurlingScreen({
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
  State<CurlingScreen> createState() => _CurlingScreenState();
}

class _CurlingScreenState extends State<CurlingScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  final List<_CurlingStone> _stones = <_CurlingStone>[];
  List<int> _scores = <int>[0, 0];
  List<int> _thrown = <int>[0, 0];
  int _activePlayer = 0;
  int _curlDir = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isSimulating = false;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _status = 'Flick stone upward (or pull back) toward the house!';

  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const int _stonesPerPlayer = 4;
  static const double _stoneRadius = 0.045;
  static const Offset _button = Offset(0.5, 0.24);
  static const double _houseRadius = 0.26;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.curling);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.curling),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'curling_${DateTime.now().millisecondsSinceEpoch}';
    _stones.clear();
    _scores = <int>[0, 0];
    _thrown = <int>[0, 0];
    _activePlayer = 0;
    _curlDir = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isSimulating = false;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _isDragging = false;
    _status = 'Flick upward or pull back to slide stone!';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (!_isSimulating || _isFinished) return;

    const substeps = 4;
    final subDt = dt / substeps;
    bool anyMoving = false;

    for (int step = 0; step < substeps; step++) {
      for (final s in _stones) {
        if (s.outOfPlay) continue;
        final spd = s.speed;
        if (spd > 0.004) {
          anyMoving = true;
          // Curl increases subtly as stone slows down
          final curlForce = s.curlDir * 0.14 * (1.1 - (spd / 1.4).clamp(0.0, 0.8));
          s.vx += curlForce * subDt;

          s.x += s.vx * subDt;
          s.y += s.vy * subDt;

          // Low ice friction
          final decel = 0.44 * subDt;
          final nextSpd = math.max(0.0, spd - decel);
          if (nextSpd <= 0.005) {
            s.vx = 0;
            s.vy = 0;
          } else {
            final scale = nextSpd / spd;
            s.vx *= scale;
            s.vy *= scale;
          }

          // Out of play boundaries (side boards & back line)
          if (s.x < _stoneRadius ||
              s.x > 1.0 - _stoneRadius ||
              s.y < 0.04) {
            s.outOfPlay = true;
            s.vx = 0;
            s.vy = 0;
          }
        }
      }

      // Stone-to-stone elastic collisions
      for (int i = 0; i < _stones.length; i++) {
        final a = _stones[i];
        if (a.outOfPlay) continue;
        for (int j = i + 1; j < _stones.length; j++) {
          final b = _stones[j];
          if (b.outOfPlay) continue;
          final dx = b.x - a.x;
          final dy = b.y - a.y;
          final dist = hypot(dx, dy);
          final minDist = _stoneRadius * 2;
          if (dist > 0 && dist < minDist) {
            final nx = dx / dist;
            final ny = dy / dist;
            final overlap = (minDist - dist) * 0.51;
            a.x -= nx * overlap;
            a.y -= ny * overlap;
            b.x += nx * overlap;
            b.y += ny * overlap;

            final rvx = b.vx - a.vx;
            final rvy = b.vy - a.vy;
            final velAlongNormal = rvx * nx + rvy * ny;
            if (velAlongNormal < 0) {
              const e = 0.90;
              final jImpulse = -(1 + e) * velAlongNormal * 0.5;
              a.vx -= jImpulse * nx;
              a.vy -= jImpulse * ny;
              b.vx += jImpulse * nx;
              b.vy += jImpulse * ny;
              ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
              ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
            }
          }
        }
      }
    }

    setState(() {
      _recomputeHouseScores();
    });

    if (!anyMoving) {
      _onAllStonesSettled();
    }
  }

  void _recomputeHouseScores() {
    final inHouse = _stones
        .where((s) =>
            !s.outOfPlay &&
            hypot(s.x - _button.dx, s.y - _button.dy) <=
                _houseRadius + _stoneRadius * 0.6)
        .toList();

    if (inHouse.isEmpty) {
      _scores = <int>[0, 0];
      return;
    }

    inHouse.sort((a, b) {
      final da = hypot(a.x - _button.dx, a.y - _button.dy);
      final db = hypot(b.x - _button.dx, b.y - _button.dy);
      return da.compareTo(db);
    });

    final shotOwner = inHouse.first.playerIndex;
    int pts = 0;
    for (final s in inHouse) {
      if (s.playerIndex == shotOwner) {
        pts++;
      } else {
        break;
      }
    }
    _scores = shotOwner == 0 ? <int>[pts, 0] : <int>[0, pts];
  }

  void _onAllStonesSettled() {
    _isSimulating = false;
    _recomputeHouseScores();

    final allThrown =
        _thrown[0] >= _stonesPerPlayer && _thrown[1] >= _stonesPerPlayer;
    if (allThrown) {
      int? winner;
      if (_scores[0] > _scores[1]) {
        winner = 0;
      } else if (_scores[1] > _scores[0]) {
        winner = 1;
      }
      _finishMatch(winner: winner);
      return;
    }

    setState(() {
      _activePlayer = 1 - _activePlayer;
      _status = _vsBot && _activePlayer == 1
          ? 'Bot is reading the house...'
          : 'Your slide! ${_stonesPerPlayer - _thrown[_activePlayer]} left';
    });
    _maybeScheduleBotSlide();
  }

  void _launchStone(double vx, double vy, int curlDir) {
    if (_isSimulating || _isFinished) return;
    _stones.add(_CurlingStone(
      x: 0.5,
      y: 0.87,
      vx: vx,
      vy: vy,
      curlDir: curlDir,
      playerIndex: _activePlayer,
    ));
    _thrown[_activePlayer]++;
    _moveCount++;
    _isSimulating = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});
  }

  void _maybeScheduleBotSlide() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer != 1 || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 620), () {
      if (!mounted || _isFinished || _isSimulating || _activePlayer != 1) return;
      final active = _stones.where((s) => !s.outOfPlay).toList();
      _CurlingStone? p0Closest;
      double bestDist = 999;
      for (final s in active) {
        final d = hypot(s.x - _button.dx, s.y - _button.dy);
        if (s.playerIndex == 0 && d <= _houseRadius + 0.05 && d < bestDist) {
          bestDist = d;
          p0Closest = s;
        }
      }

      double targetX = _button.dx;
      double targetY = _button.dy;
      double extraSpeed = 0.0;
      if (_difficulty != BotDifficulty.easy && p0Closest != null) {
        // Knock out P0's shot stone
        targetX = p0Closest.x;
        targetY = p0Closest.y;
        extraSpeed = _difficulty == BotDifficulty.superHard ? 0.34 : 0.25;
      }

      final dx = targetX - 0.5;
      final dy = targetY - 0.87;
      final dist = hypot(dx, dy);
      // v^2 = 2 * a * dist, a = 0.44
      final idealSpeed = math.sqrt(2 * 0.44 * dist) + extraSpeed;

      final sigmaAngle = switch (_difficulty) {
        BotDifficulty.easy => 0.16,
        BotDifficulty.hard => 0.055,
        BotDifficulty.superHard => 0.018,
      };
      final sigmaSpeed = switch (_difficulty) {
        BotDifficulty.easy => 0.18,
        BotDifficulty.hard => 0.06,
        BotDifficulty.superHard => 0.02,
      };

      final angle = math.atan2(dy, dx) + _gaussianNoise(_rng, sigmaAngle);
      final spd = (idealSpeed + _gaussianNoise(_rng, sigmaSpeed)).clamp(0.45, 1.35);
      _launchStone(math.cos(angle) * spd, math.sin(angle) * spd, 0);
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Blank end! Both players scored 0.'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: 2, names: _playerNames, difficulty: _difficulty)} scores ${_scores[winner]} in the house!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner == 1 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.curling,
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
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.curling);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer == 1;

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: 'pts',
      statusBanner: _status,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 0.68,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final h = box.maxHeight;
                    return GestureDetector(
                      onPanStart: (!isBotTurn && !_isSimulating && !_isFinished)
                          ? (d) {
                              setState(() {
                                _isDragging = true;
                                _dragStart = d.localPosition;
                                _dragCurrent = d.localPosition;
                              });
                            }
                          : null,
                      onPanUpdate: _isDragging
                          ? (d) => setState(() => _dragCurrent = d.localPosition)
                          : null,
                      onPanEnd: _isDragging
                          ? (details) {
                              final delta = _dragCurrent - _dragStart;
                              setState(() => _isDragging = false);
                              if (delta.distance < 14) return;
                              // Support upward flick OR pull-back slingshot
                              Offset dirVec;
                              if (delta.dy < -12) {
                                dirVec = delta;
                              } else if (delta.dy > 12) {
                                dirVec = -delta;
                              } else {
                                return;
                              }
                              final flickSpd = details.velocity.pixelsPerSecond.distance;
                              final normDist = (dirVec.distance / (h * 0.25)).clamp(0.3, 1.0);
                              final speed = math.max(
                                0.42 + normDist * 0.82,
                                (flickSpd / (h * 1.4)).clamp(0.4, 1.28),
                              ).clamp(0.42, 1.32);
                              final ang = math.atan2(dirVec.dy, dirVec.dx);
                              _launchStone(
                                math.cos(ang) * speed,
                                math.sin(ang) * speed,
                                _curlDir,
                              );
                            }
                          : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1424),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: activeColor.withValues(alpha: 0.4),
                            width: 1.8,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: CustomPaint(
                            size: Size(w, h),
                            painter: _CurlingPainter(
                              stones: _stones,
                              stoneRadius: _stoneRadius,
                              button: _button,
                              houseRadius: _houseRadius,
                              activePlayer: _activePlayer,
                              showReadyStone: !_isSimulating && !_isFinished,
                              isDragging: _isDragging,
                              dragStart: _dragStart,
                              dragCurrent: _dragCurrent,
                              curlDir: _curlDir,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _CurlChip(
                label: '↺ Left',
                selected: _curlDir == -1,
                color: activeColor,
                onTap: () => setState(() => _curlDir = -1),
              ),
              _CurlChip(
                label: '• Straight',
                selected: _curlDir == 0,
                color: activeColor,
                onTap: () => setState(() => _curlDir = 0),
              ),
              _CurlChip(
                label: '↻ Right',
                selected: _curlDir == 1,
                color: activeColor,
                onTap: () => setState(() => _curlDir = 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CurlChip extends StatelessWidget {
  const _CurlChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.22) : ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : ArcadeColors.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : ArcadeColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _CurlingPainter extends CustomPainter {
  _CurlingPainter({
    required this.stones,
    required this.stoneRadius,
    required this.button,
    required this.houseRadius,
    required this.activePlayer,
    required this.showReadyStone,
    required this.isDragging,
    required this.dragStart,
    required this.dragCurrent,
    required this.curlDir,
  });

  final List<_CurlingStone> stones;
  final double stoneRadius;
  final Offset button;
  final double houseRadius;
  final int activePlayer;
  final bool showReadyStone;
  final bool isDragging;
  final Offset dragStart;
  final Offset dragCurrent;
  final int curlDir;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Ice sheet center line & hog lines
    canvas.drawLine(
      Offset(w * 0.5, 0),
      Offset(w * 0.5, h),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 1.4,
    );
    canvas.drawLine(
      Offset(0, h * 0.04),
      Offset(w, h * 0.04),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.45)
        ..strokeWidth = 2,
    );
    canvas.drawLine(
      Offset(0, h * 0.68),
      Offset(w, h * 0.68),
      Paint()
        ..color = ArcadeColors.cyan.withValues(alpha: 0.35)
        ..strokeWidth = 2,
    );

    // House rings
    final houseCenter = Offset(button.dx * w, button.dy * h);
    final hr = houseRadius * w;
    canvas.drawCircle(
      houseCenter,
      hr,
      Paint()..color = ArcadeColors.cyan.withValues(alpha: 0.25),
    );
    canvas.drawCircle(
      houseCenter,
      hr * 0.68,
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );
    canvas.drawCircle(
      houseCenter,
      hr * 0.38,
      Paint()..color = ArcadeColors.coral.withValues(alpha: 0.34),
    );
    canvas.drawCircle(
      houseCenter,
      hr * 0.14,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // Existing stones
    final sr = stoneRadius * w;
    for (final s in stones) {
      if (s.outOfPlay) continue;
      _drawStone(
        canvas,
        Offset(s.x * w, s.y * h),
        sr,
        ArcadeColors.playerColor(s.playerIndex),
      );
    }

    // Ready stone in hack
    if (showReadyStone) {
      final readyPos = Offset(w * 0.5, h * 0.87);
      final c = ArcadeColors.playerColor(activePlayer);
      _drawStone(canvas, readyPos, sr, c);

      if (isDragging) {
        final delta = dragCurrent - dragStart;
        if (delta.distance > 12) {
          final aimDir = delta.dy < 0 ? delta : -delta;
          final norm = aimDir / aimDir.distance;
          final power = (aimDir.distance / (h * 0.25)).clamp(0.25, 1.0);
          for (int i = 1; i <= 5; i++) {
            final p = readyPos +
                Offset(
                  norm.dx * i * 24 * power + curlDir * i * i * 1.6,
                  norm.dy * i * 24 * power,
                );
            canvas.drawCircle(
              p,
              3,
              Paint()..color = c.withValues(alpha: 0.9 - i * 0.14),
            );
          }
        }
      }
    }
  }

  void _drawStone(Canvas canvas, Offset center, double r, Color color) {
    canvas.drawCircle(
      center,
      r * 1.15,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()..color = const Color(0xFF28344E),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(center, r * 0.56, Paint()..color = color);
    canvas.drawLine(
      center - Offset(0, r * 0.25),
      center + Offset(0, r * 0.25),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CurlingPainter oldDelegate) => true;
}

// ===========================================================================
// 4. DISC GOLF (GameId.discGolf)
// ===========================================================================

class _TreeObstacle {
  const _TreeObstacle(this.x, this.y, this.radius);
  final double x;
  final double y;
  final double radius;
}

class _DiscGolfHole {
  const _DiscGolfHole({
    required this.name,
    required this.par,
    required this.tee,
    required this.basket,
    required this.trees,
  });

  final String name;
  final int par;
  final Offset tee;
  final Offset basket;
  final List<_TreeObstacle> trees;
}

class DiscGolfScreen extends StatefulWidget {
  const DiscGolfScreen({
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
  State<DiscGolfScreen> createState() => _DiscGolfScreenState();
}

class _DiscGolfScreenState extends State<DiscGolfScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  static const List<_DiscGolfHole> _holes = <_DiscGolfHole>[
    _DiscGolfHole(
      name: 'Meadow Fade',
      par: 3,
      tee: Offset(0.50, 0.89),
      basket: Offset(0.50, 0.14),
      trees: <_TreeObstacle>[
        _TreeObstacle(0.62, 0.56, 0.065),
        _TreeObstacle(0.36, 0.36, 0.065),
      ],
    ),
    _DiscGolfHole(
      name: 'Twin Pines',
      par: 3,
      tee: Offset(0.26, 0.89),
      basket: Offset(0.72, 0.14),
      trees: <_TreeObstacle>[
        _TreeObstacle(0.45, 0.62, 0.070),
        _TreeObstacle(0.58, 0.42, 0.070),
        _TreeObstacle(0.34, 0.28, 0.055),
      ],
    ),
    _DiscGolfHole(
      name: 'S-Bend Grove',
      par: 4,
      tee: Offset(0.50, 0.90),
      basket: Offset(0.48, 0.13),
      trees: <_TreeObstacle>[
        _TreeObstacle(0.32, 0.66, 0.070),
        _TreeObstacle(0.68, 0.52, 0.075),
        _TreeObstacle(0.35, 0.34, 0.070),
        _TreeObstacle(0.65, 0.24, 0.055),
      ],
    ),
    _DiscGolfHole(
      name: 'Island Basket',
      par: 4,
      tee: Offset(0.50, 0.90),
      basket: Offset(0.50, 0.15),
      trees: <_TreeObstacle>[
        _TreeObstacle(0.30, 0.65, 0.065),
        _TreeObstacle(0.70, 0.65, 0.065),
        _TreeObstacle(0.50, 0.48, 0.075),
        _TreeObstacle(0.33, 0.26, 0.055),
        _TreeObstacle(0.67, 0.26, 0.055),
      ],
    ),
  ];

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late List<int> _totalStrokes;
  late List<int> _holeStrokes;
  late List<Offset> _lies;
  late List<bool> _holedOut;
  int _holeIndex = 0;
  int _activePlayer = 0;
  int _curveDir = 0; // -1 left curve, 0 straight, +1 right curve
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFlying = false;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _status = 'Swipe to throw disc toward the chain basket!';

  // Disc flight state
  double _discX = 0.5;
  double _discY = 0.89;
  double _discVx = 0.0;
  double _discVy = 0.0;
  int _activeCurve = 0;

  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const double _discRadius = 0.028;
  static const double _basketRadius = 0.050;
  static const int _maxStrokesPerHole = 7;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.discGolf);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.discGolf),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'discgolf_${DateTime.now().millisecondsSinceEpoch}';
    _totalStrokes = List<int>.filled(_playerCount, 0);
    _holeIndex = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFlying = false;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _setupHole(0);
  }

  void _setupHole(int index) {
    _holeIndex = index;
    final hole = _holes[index];
    _holeStrokes = List<int>.filled(_playerCount, 0);
    _lies = List<Offset>.filled(_playerCount, hole.tee);
    _holedOut = List<bool>.filled(_playerCount, false);
    _activePlayer = 0;
    _curveDir = 0;
    _discX = hole.tee.dx;
    _discY = hole.tee.dy;
    _status = 'Hole ${index + 1}/4 · ${hole.name} (Par ${hole.par})';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (!_isFlying || _isFinished) return;

    final hole = _holes[_holeIndex];
    const substeps = 3;
    final subDt = dt / substeps;

    for (int s = 0; s < substeps; s++) {
      final spd = hypot(_discVx, _discVy);
      if (spd <= 0.015) {
        _discVx = 0;
        _discVy = 0;
        _finishFlight(holed: false);
        return;
      }

      // Curve perpendicular to velocity + natural fade at low speed
      final nx = -_discVy / spd;
      final ny = _discVx / spd;
      final curveAccel = _activeCurve * 0.42 + (spd < 0.35 ? -0.14 : 0.0);
      _discVx += nx * curveAccel * subDt;
      _discVy += ny * curveAccel * subDt;

      _discX += _discVx * subDt;
      _discY += _discVy * subDt;

      // Air drag
      final drag = math.pow(0.976, subDt * 60).toDouble();
      _discVx *= drag;
      _discVy *= drag;

      // Side/end boundary bounce
      if (_discX < _discRadius) {
        _discX = _discRadius;
        _discVx = _discVx.abs() * 0.55;
      } else if (_discX > 1.0 - _discRadius) {
        _discX = 1.0 - _discRadius;
        _discVx = -_discVx.abs() * 0.55;
      }
      if (_discY < _discRadius) {
        _discY = _discRadius;
        _discVy = _discVy.abs() * 0.55;
      } else if (_discY > 0.96) {
        _discY = 0.96;
        _discVy = -_discVy.abs() * 0.55;
      }

      // Tree collisions
      for (final tree in hole.trees) {
        final dx = _discX - tree.x;
        final dy = _discY - tree.y;
        final dist = hypot(dx, dy);
        final minDist = tree.radius + _discRadius;
        if (dist > 0 && dist < minDist) {
          final cx = dx / dist;
          final cy = dy / dist;
          _discX = tree.x + cx * minDist;
          _discY = tree.y + cy * minDist;
          final dot = _discVx * cx + _discVy * cy;
          if (dot < 0) {
            _discVx = (_discVx - 2 * dot * cx) * 0.52;
            _discVy = (_discVy - 2 * dot * cy) * 0.52;
            ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
            ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
          }
        }
      }

      // Chain basket catch
      final bDist = hypot(_discX - hole.basket.dx, _discY - hole.basket.dy);
      if (bDist <= _basketRadius && hypot(_discVx, _discVy) < 1.35) {
        _discX = hole.basket.dx;
        _discY = hole.basket.dy;
        _discVx = 0;
        _discVy = 0;
        _finishFlight(holed: true);
        return;
      }
    }

    setState(() {});
  }

  void _finishFlight({required bool holed}) {
    _isFlying = false;
    _lies[_activePlayer] = Offset(_discX, _discY);
    if (holed || _holeStrokes[_activePlayer] >= _maxStrokesPerHole) {
      _holedOut[_activePlayer] = true;
      if (holed) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
        final st = _holeStrokes[_activePlayer];
        final par = _holes[_holeIndex].par;
        _status = st == 1
            ? 'ACE!!'
            : st < par
                ? 'BIRDIE ($st strokes)!'
                : st == par
                    ? 'PAR ($st strokes)'
                    : '+${st - par} Bogey ($st strokes)';
      } else {
        _status = 'Max strokes reached on hole.';
      }
    }

    if (_holedOut.every((h) => h)) {
      if (_holeIndex + 1 >= _holes.length) {
        final best = _totalStrokes.reduce(math.min);
        final tied = _totalStrokes.where((s) => s == best).length > 1;
        _finishMatch(winner: tied ? null : _totalStrokes.indexOf(best));
        return;
      }
      setState(() {});
      Future<void>.delayed(const Duration(milliseconds: 700), () {
        if (!mounted || _isFinished) return;
        setState(() => _setupHole(_holeIndex + 1));
        _maybeScheduleBotThrow();
      });
      return;
    }

    // Next player not yet holed out
    int next = (_activePlayer + 1) % _playerCount;
    while (_holedOut[next]) {
      next = (next + 1) % _playerCount;
    }
    setState(() {
      _activePlayer = next;
    });
    _maybeScheduleBotThrow();
  }

  void _throwDisc(double vx, double vy, int curve) {
    if (_isFlying || _isFinished) return;
    final lie = _lies[_activePlayer];
    _discX = lie.dx;
    _discY = lie.dy;
    _discVx = vx;
    _discVy = vy;
    _activeCurve = curve;
    _holeStrokes[_activePlayer]++;
    _totalStrokes[_activePlayer]++;
    _moveCount++;
    _isFlying = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});
  }

  double _simulateCandidateEndDist(
      Offset start, _DiscGolfHole hole, double vx, double vy, int curve) {
    var x = start.dx;
    var y = start.dy;
    var cvx = vx;
    var cvy = vy;
    for (int i = 0; i < 160; i++) {
      final spd = hypot(cvx, cvy);
      if (spd <= 0.02) break;
      final nx = -cvy / spd;
      final ny = cvx / spd;
      final curveAccel = curve * 0.42 + (spd < 0.35 ? -0.14 : 0.0);
      cvx += nx * curveAccel * 0.016;
      cvy += ny * curveAccel * 0.016;
      x += cvx * 0.016;
      y += cvy * 0.016;
      cvx *= 0.976;
      cvy *= 0.976;
      for (final t in hole.trees) {
        if (hypot(x - t.x, y - t.y) < t.radius + _discRadius) {
          return 9.9; // penalize hitting trees
        }
      }
      if (hypot(x - hole.basket.dx, y - hole.basket.dy) <= _basketRadius) {
        return 0.0;
      }
    }
    return hypot(x - hole.basket.dx, y - hole.basket.dy);
  }

  void _maybeScheduleBotThrow() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer == 0 || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || _isFinished || _isFlying || _activePlayer == 0) return;
      final hole = _holes[_holeIndex];
      final lie = _lies[_activePlayer];
      final baseAngle = math.atan2(hole.basket.dy - lie.dy, hole.basket.dx - lie.dx);
      final dist = hypot(hole.basket.dx - lie.dx, hole.basket.dy - lie.dy);

      double bestVx = math.cos(baseAngle) * 1.1;
      double bestVy = math.sin(baseAngle) * 1.1;
      int bestCurve = 0;

      if (_difficulty == BotDifficulty.easy) {
        final ang = baseAngle + _gaussianNoise(_rng, 0.28);
        final spd = (0.7 + dist * 1.1 + _gaussianNoise(_rng, 0.25)).clamp(0.45, 1.55);
        bestVx = math.cos(ang) * spd;
        bestVy = math.sin(ang) * spd;
        bestCurve = _rng.nextInt(3) - 1;
      } else {
        double bestScore = 999;
        final angleSamples = _difficulty == BotDifficulty.superHard ? 9 : 5;
        final curves = <int>[-1, 0, 1];
        for (int ai = 0; ai < angleSamples; ai++) {
          final off = (ai - (angleSamples - 1) / 2) * 0.14;
          for (final c in curves) {
            for (final sp in <double>[0.85, 1.15, 1.45]) {
              final spd = (sp * (0.55 + dist * 0.7)).clamp(0.4, 1.6);
              final vx = math.cos(baseAngle + off) * spd;
              final vy = math.sin(baseAngle + off) * spd;
              final d = _simulateCandidateEndDist(lie, hole, vx, vy, c);
              if (d < bestScore) {
                bestScore = d;
                bestVx = vx;
                bestVy = vy;
                bestCurve = c;
              }
            }
          }
        }
        final jitter = _difficulty == BotDifficulty.superHard ? 0.025 : 0.09;
        bestVx += _gaussianNoise(_rng, jitter);
        bestVy += _gaussianNoise(_rng, jitter);
      }
      _throwDisc(bestVx, bestVy, bestCurve);
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Tied at ${_totalStrokes[0]} strokes!'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} wins with ${_totalStrokes[winner]} strokes!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.discGolf,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_totalStrokes),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.discGolf);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer > 0;
    final hole = _holes[_holeIndex];

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _totalStrokes,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: 'stk',
      statusBanner: _status,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onChangePlayerCount: (c) => setState(() {
        _playerCount = c;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 0.72,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final h = box.maxHeight;
                    return GestureDetector(
                      onPanStart: (!isBotTurn && !_isFlying && !_isFinished)
                          ? (d) {
                              setState(() {
                                _isDragging = true;
                                _dragStart = d.localPosition;
                                _dragCurrent = d.localPosition;
                              });
                            }
                          : null,
                      onPanUpdate: _isDragging
                          ? (d) => setState(() => _dragCurrent = d.localPosition)
                          : null,
                      onPanEnd: _isDragging
                          ? (_) {
                              final delta = _dragCurrent - _dragStart;
                              setState(() => _isDragging = false);
                              if (delta.distance < 14) return;
                              final dir = delta.dy < -10 ? delta : -delta;
                              final ang = math.atan2(dir.dy, dir.dx);
                              final power = (dir.distance / (h * 0.24)).clamp(0.28, 1.0);
                              final spd = 0.45 + power * 1.15;
                              _throwDisc(
                                math.cos(ang) * spd,
                                math.sin(ang) * spd,
                                _curveDir,
                              );
                            }
                          : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B1918),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: activeColor.withValues(alpha: 0.4),
                            width: 1.8,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: CustomPaint(
                            size: Size(w, h),
                            painter: _DiscGolfPainter(
                              hole: hole,
                              lies: _lies,
                              holedOut: _holedOut,
                              activePlayer: _activePlayer,
                              isFlying: _isFlying,
                              flyingPos: Offset(_discX, _discY),
                              discRadius: _discRadius,
                              basketRadius: _basketRadius,
                              isDragging: _isDragging,
                              dragStart: _dragStart,
                              dragCurrent: _dragCurrent,
                              curveDir: _curveDir,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              _CurlChip(
                label: '↺ Hyzer',
                selected: _curveDir == -1,
                color: activeColor,
                onTap: () => setState(() => _curveDir = -1),
              ),
              const SizedBox(width: 8),
              _CurlChip(
                label: '• Flat',
                selected: _curveDir == 0,
                color: activeColor,
                onTap: () => setState(() => _curveDir = 0),
              ),
              const SizedBox(width: 8),
              _CurlChip(
                label: '↻ Anhyzer',
                selected: _curveDir == 1,
                color: activeColor,
                onTap: () => setState(() => _curveDir = 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DiscGolfPainter extends CustomPainter {
  _DiscGolfPainter({
    required this.hole,
    required this.lies,
    required this.holedOut,
    required this.activePlayer,
    required this.isFlying,
    required this.flyingPos,
    required this.discRadius,
    required this.basketRadius,
    required this.isDragging,
    required this.dragStart,
    required this.dragCurrent,
    required this.curveDir,
  });

  final _DiscGolfHole hole;
  final List<Offset> lies;
  final List<bool> holedOut;
  final int activePlayer;
  final bool isFlying;
  final Offset flyingPos;
  final double discRadius;
  final double basketRadius;
  final bool isDragging;
  final Offset dragStart;
  final Offset dragCurrent;
  final int curveDir;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Fairway path
    final fairwayPaint = Paint()
      ..color = ArcadeColors.emerald.withValues(alpha: 0.08)
      ..strokeWidth = w * 0.42
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(hole.tee.dx * w, hole.tee.dy * h),
      Offset(hole.basket.dx * w, hole.basket.dy * h),
      fairwayPaint,
    );

    // Tee pad
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(hole.tee.dx * w, hole.tee.dy * h),
          width: 44,
          height: 14,
        ),
        const Radius.circular(6),
      ),
      Paint()..color = ArcadeColors.textMuted.withValues(alpha: 0.35),
    );

    // Tree pillars
    for (final t in hole.trees) {
      final tc = Offset(t.x * w, t.y * h);
      final tr = t.radius * w;
      canvas.drawCircle(
        tc,
        tr * 1.15,
        Paint()..color = ArcadeColors.emerald.withValues(alpha: 0.14),
      );
      canvas.drawCircle(
        tc,
        tr,
        Paint()..color = const Color(0xFF173D31),
      );
      canvas.drawCircle(
        tc,
        tr * 0.52,
        Paint()..color = const Color(0xFF225C49),
      );
      canvas.drawCircle(
        tc,
        tr,
        Paint()
          ..color = ArcadeColors.emerald.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Chain basket
    final bc = Offset(hole.basket.dx * w, hole.basket.dy * h);
    final br = basketRadius * w;
    canvas.drawCircle(
      bc,
      br * 1.4,
      Paint()..color = ArcadeColors.amber.withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      bc,
      br,
      Paint()
        ..color = ArcadeColors.amber
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(bc, br * 0.36, Paint()..color = ArcadeColors.amber);

    // Player discs at lies
    final dr = discRadius * w;
    for (int i = 0; i < lies.length; i++) {
      if (holedOut[i]) continue;
      if (isFlying && i == activePlayer) continue;
      final pos = Offset(lies[i].dx * w, lies[i].dy * h);
      final c = ArcadeColors.playerColor(i);
      canvas.drawCircle(pos, dr, Paint()..color = c);
      canvas.drawCircle(
        pos,
        dr * 0.55,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // Aim guide
    if (isDragging && !isFlying) {
      final delta = dragCurrent - dragStart;
      if (delta.distance > 12) {
        final dir = delta.dy < -10 ? delta : -delta;
        final norm = dir / dir.distance;
        final liePx = Offset(lies[activePlayer].dx * w, lies[activePlayer].dy * h);
        final c = ArcadeColors.playerColor(activePlayer);
        for (int i = 1; i <= 5; i++) {
          final p = liePx +
              Offset(
                norm.dx * i * 22 + curveDir * i * i * 2.2,
                norm.dy * i * 22,
              );
          canvas.drawCircle(
            p,
            2.8,
            Paint()..color = c.withValues(alpha: 0.9 - i * 0.14),
          );
        }
      }
    }

    // Flying disc
    if (isFlying) {
      final fPos = Offset(flyingPos.dx * w, flyingPos.dy * h);
      final c = ArcadeColors.playerColor(activePlayer);
      canvas.drawCircle(
        fPos,
        dr * 1.45,
        Paint()..color = c.withValues(alpha: 0.32),
      );
      canvas.drawCircle(fPos, dr * 1.08, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(covariant _DiscGolfPainter oldDelegate) => true;
}

// ===========================================================================
// 5. WIND BIN TOSS / PAPER TOSS (GameId.paperToss)
// ===========================================================================

class PaperTossScreen extends StatefulWidget {
  const PaperTossScreen({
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
  State<PaperTossScreen> createState() => _PaperTossScreenState();
}

class _PaperTossScreenState extends State<PaperTossScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late List<int> _scores;
  late List<int> _tossesDone;
  late List<int> _streaks;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';

  double _wind = 0.35; // -1.0 .. +1.0
  double _binX = 0.50;
  double _fanPhase = 0.0;
  String _callout = 'Read the fan wind & flick into the glowing bin!';

  // Paper flight
  bool _isFlying = false;
  double _flightT = 0.0;
  double _startX = 0.5;
  double _startY = 0.85;
  double _launchVx = 0.0;
  double _launchVy = 0.0;
  double _paperX = 0.5;
  double _paperY = 0.85;

  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const int _tossesPerPlayer = 8;
  static const double _binY = 0.25;
  static const double _rimRadius = 0.098;
  static const double _flightDuration = 0.62;
  static const double _windScale = 0.95;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.paperToss);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.paperToss),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'papertoss_${DateTime.now().millisecondsSinceEpoch}';
    _scores = List<int>.filled(_playerCount, 0);
    _tossesDone = List<int>.filled(_playerCount, 0);
    _streaks = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _isFlying = false;
    _isDragging = false;
    _paperX = 0.5;
    _paperY = 0.85;
    _rollCondition();
    _callout = 'Read the fan wind & flick into the glowing bin!';
  }

  void _rollCondition() {
    _wind = (_rng.nextDouble() * 2 - 1) * 0.92;
    const binChoices = <double>[0.36, 0.50, 0.64];
    _binX = binChoices[_rng.nextInt(binChoices.length)];
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_isFinished) return;

    setState(() {
      _fanPhase += dt * (4.0 + _wind.abs() * 14.0);
      if (_isFlying) {
        _flightT += dt / _flightDuration;
        final t = _flightT.clamp(0.0, 1.0);
        // Parabolic arc with wind drift
        _paperX = _startX + _launchVx * t + 0.5 * _wind * _windScale * t * t;
        _paperY = _startY + _launchVy * t + 0.34 * t * t;
        if (_flightT >= 1.0) {
          _resolveLanding();
        }
      }
    });
  }

  void _resolveLanding() {
    _isFlying = false;
    final dx = (_paperX - _binX).abs();
    final dy = (_paperY - _binY).abs();

    if (dx <= _rimRadius && dy <= 0.14) {
      _streaks[_activePlayer]++;
      final mult = _streaks[_activePlayer].clamp(1, 5);
      final base = dx <= _rimRadius * 0.45 ? 15 : 10;
      final gained = base * mult;
      _scores[_activePlayer] += gained;
      _callout = mult > 1
          ? 'SWISH! +$gained (${mult}x STREAK!)'
          : 'BUCKET! +$gained';
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    } else {
      _streaks[_activePlayer] = 0;
      _callout = dx <= _rimRadius * 1.4 && dy <= 0.16
          ? 'RIMMED OUT! Streak reset'
          : 'MISSED BIN!';
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    _tossesDone[_activePlayer]++;
    _moveCount++;

    if (_tossesDone.every((c) => c >= _tossesPerPlayer)) {
      final best = _scores.reduce(math.max);
      final tied = _scores.where((s) => s == best).length > 1;
      _finishMatch(winner: tied ? null : _scores.indexOf(best));
      return;
    }

    _activePlayer = (_activePlayer + 1) % _playerCount;
    _paperX = 0.5;
    _paperY = 0.85;
    _rollCondition();
    _maybeScheduleBotToss();
  }

  void _flickPaper(double vx, double vy) {
    if (_isFlying || _isFinished) return;
    _startX = 0.5;
    _startY = 0.85;
    _paperX = _startX;
    _paperY = _startY;
    _launchVx = vx;
    _launchVy = vy;
    _flightT = 0.0;
    _isFlying = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
  }

  void _maybeScheduleBotToss() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer == 0 || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 580), () {
      if (!mounted || _isFinished || _isFlying || _activePlayer == 0) return;
      final windComp = switch (_difficulty) {
        BotDifficulty.easy => 0.40,
        BotDifficulty.hard => 0.84,
        BotDifficulty.superHard => 0.98,
      };
      final sigma = switch (_difficulty) {
        BotDifficulty.easy => 0.16,
        BotDifficulty.hard => 0.062,
        BotDifficulty.superHard => 0.022,
      };

      // At t=1: x = startX + vx + 0.5*wind*windScale; y = startY + vy + 0.34
      final idealVx = _binX - 0.5 - 0.5 * _wind * _windScale * windComp;
      final idealVy = _binY - 0.85 - 0.34;
      _flickPaper(
        idealVx + _gaussianNoise(_rng, sigma),
        idealVy + _gaussianNoise(_rng, sigma * 0.65),
      );
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Draw at ${_scores[0]} pts!'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} wins with ${_scores[winner]} pts!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.paperToss,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.paperToss);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer > 0;
    final left = _tossesPerPlayer - _tossesDone[_activePlayer];
    final streak = _streaks[_activePlayer];

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: 'pts',
      statusBanner:
          '$left tosses left${streak > 0 ? " · ${streak}x Streak" : ""} · $_callout',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onChangePlayerCount: (c) => setState(() {
        _playerCount = c;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Center(
        child: AspectRatio(
          aspectRatio: 0.76,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              return GestureDetector(
                onPanStart: (!isBotTurn && !_isFlying && !_isFinished)
                    ? (d) {
                        setState(() {
                          _isDragging = true;
                          _dragStart = d.localPosition;
                          _dragCurrent = d.localPosition;
                        });
                      }
                    : null,
                onPanUpdate: _isDragging
                    ? (d) => setState(() => _dragCurrent = d.localPosition)
                    : null,
                onPanEnd: _isDragging
                    ? (_) {
                        final delta = _dragCurrent - _dragStart;
                        setState(() => _isDragging = false);
                        if (delta.dy > -16) return;
                        final normDx = (delta.dx / w) * 1.45;
                        final power = (-delta.dy / (h * 0.34)).clamp(0.45, 1.35);
                        final vy = -0.94 * power;
                        _flickPaper(normDx.clamp(-0.95, 0.95), vy);
                      }
                    : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.38),
                      width: 1.8,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: CustomPaint(
                      size: Size(w, h),
                      painter: _PaperTossPainter(
                        wind: _wind,
                        fanPhase: _fanPhase,
                        binX: _binX,
                        binY: _binY,
                        rimRadius: _rimRadius,
                        paperPos: Offset(_paperX, _paperY),
                        flightT: _isFlying ? _flightT : 0.0,
                        isFlying: _isFlying,
                        activeColor: activeColor,
                        isDragging: _isDragging,
                        dragStart: _dragStart,
                        dragCurrent: _dragCurrent,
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

class _PaperTossPainter extends CustomPainter {
  _PaperTossPainter({
    required this.wind,
    required this.fanPhase,
    required this.binX,
    required this.binY,
    required this.rimRadius,
    required this.paperPos,
    required this.flightT,
    required this.isFlying,
    required this.activeColor,
    required this.isDragging,
    required this.dragStart,
    required this.dragCurrent,
  });

  final double wind;
  final double fanPhase;
  final double binX;
  final double binY;
  final double rimRadius;
  final Offset paperPos;
  final double flightT;
  final bool isFlying;
  final Color activeColor;
  final bool isDragging;
  final Offset dragStart;
  final Offset dragCurrent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Perspective office floor lines
    canvas.drawLine(
      Offset(w * 0.14, h),
      Offset(w * 0.32, h * 0.25),
      Paint()..color = ArcadeColors.borderSubtle.withValues(alpha: 0.25),
    );
    canvas.drawLine(
      Offset(w * 0.86, h),
      Offset(w * 0.68, h * 0.25),
      Paint()..color = ArcadeColors.borderSubtle.withValues(alpha: 0.25),
    );

    // Side Fan indicator
    final onLeft = wind >= 0;
    final fanCenter = Offset(onLeft ? 38 : w - 38, h * 0.48);
    canvas.drawCircle(
      fanCenter,
      24,
      Paint()..color = ArcadeColors.bgElevated,
    );
    canvas.drawCircle(
      fanCenter,
      24,
      Paint()
        ..color = ArcadeColors.cyan.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (int i = 0; i < 3; i++) {
      final a = fanPhase + i * (2 * math.pi / 3);
      canvas.drawLine(
        fanCenter,
        fanCenter + Offset(math.cos(a) * 18, math.sin(a) * 18),
        Paint()
          ..color = ArcadeColors.cyan
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );
    }

    // Wind streaks across lane
    final streakDir = wind >= 0 ? 1.0 : -1.0;
    final streakLen = (14 + wind.abs() * 44) * streakDir;
    for (int i = 0; i < 4; i++) {
      final y = h * (0.36 + i * 0.10);
      final xShift = ((fanPhase * 22 + i * 70) % (w * 0.7)) + w * 0.15;
      final sx = wind >= 0 ? xShift : w - xShift;
      canvas.drawLine(
        Offset(sx, y),
        Offset(sx + streakLen, y),
        Paint()
          ..color = ArcadeColors.cyan.withValues(alpha: 0.24)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }

    // Wind numerical label
    final windTp = TextPainter(
      text: TextSpan(
        text: 'WIND ${(wind.abs() * 10).toStringAsFixed(1)} ${wind >= 0 ? "→" : "←"}',
        style: const TextStyle(
          color: ArcadeColors.cyan,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    windTp.paint(canvas, Offset(w / 2 - windTp.width / 2, 14));

    // Glowing Bin
    final bc = Offset(binX * w, binY * h);
    final rr = rimRadius * w;
    final binBody = Path()
      ..moveTo(bc.dx - rr, bc.dy)
      ..lineTo(bc.dx - rr * 0.74, bc.dy + rr * 1.45)
      ..lineTo(bc.dx + rr * 0.74, bc.dy + rr * 1.45)
      ..lineTo(bc.dx + rr, bc.dy)
      ..close();
    canvas.drawPath(
      binBody,
      Paint()..color = ArcadeColors.amber.withValues(alpha: 0.16),
    );
    canvas.drawPath(
      binBody,
      Paint()
        ..color = ArcadeColors.amber.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawOval(
      Rect.fromCenter(center: bc, width: rr * 2, height: rr * 0.56),
      Paint()
        ..color = ArcadeColors.amber
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // Drag indicator
    if (isDragging && !isFlying && dragCurrent.dy < dragStart.dy - 10) {
      final delta = dragCurrent - dragStart;
      final startPx = Offset(w * 0.5, h * 0.85);
      for (int i = 1; i <= 4; i++) {
        canvas.drawCircle(
          startPx + Offset(delta.dx * i * 0.2, delta.dy * i * 0.2),
          3,
          Paint()..color = activeColor.withValues(alpha: 0.85 - i * 0.16),
        );
      }
    }

    // Crumpled paper ball
    final pPx = Offset(paperPos.dx * w, paperPos.dy * h);
    final arcScale = isFlying
        ? (1.0 + math.sin(flightT * math.pi) * 0.35 - flightT * 0.45)
        : 1.0;
    final ballR = 16.0 * arcScale;
    canvas.drawCircle(
      pPx,
      ballR * 1.25,
      Paint()..color = activeColor.withValues(alpha: 0.25),
    );
    canvas.drawCircle(pPx, ballR, Paint()..color = const Color(0xFFEAF0FF));
    canvas.drawCircle(
      pPx,
      ballR,
      Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _PaperTossPainter oldDelegate) => true;
}

// ===========================================================================
// 6. KNIFE HIT (GameId.knifeHit)
// ===========================================================================

class _EmbeddedKnife {
  const _EmbeddedKnife({required this.angle, required this.playerIndex});
  final double angle;
  final int playerIndex;
}

class KnifeHitScreen extends StatefulWidget {
  const KnifeHitScreen({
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
  State<KnifeHitScreen> createState() => _KnifeHitScreenState();
}

class _KnifeHitScreenState extends State<KnifeHitScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late int _playerCount;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  late List<int> _scores;
  late List<int> _lives;
  int _activePlayer = 0;
  int _stage = 1;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _callout = 'Tap to embed your blade into an open gap!';

  double _wheelAngle = 0.0;
  double _wheelTime = 0.0;
  final List<_EmbeddedKnife> _knives = <_EmbeddedKnife>[];
  double? _bonusOrbAngle;

  // Knife projectile state
  bool _knifeFlying = false;
  double _knifeY = 0.85;
  bool _clanging = false;
  double _clangX = 0.5;
  double _clangY = 0.55;
  double _clangVx = 0.0;
  double _clangVy = 0.0;
  double _clangSpin = 0.0;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const double _wheelCenterY = 0.36;
  static const double _wheelRadius = 0.195;
  static const double _knifeSpeed = 2.65;
  static const double _collisionAngle = 0.24; // ~13.7 deg
  static const int _maxTurns = 24;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.knifeHit);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.knifeHit),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerCount = cfg.playerCount;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'knifehit_${DateTime.now().millisecondsSinceEpoch}';
    _scores = List<int>.filled(_playerCount, 0);
    _lives = List<int>.filled(_playerCount, 2);
    _activePlayer = 0;
    _stage = 1;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _knifeFlying = false;
    _clanging = false;
    _knifeY = 0.85;
    _setupWheel(seedBlades: 2);
    _callout = 'Tap to embed blade! Avoid existing blades!';
  }

  void _setupWheel({required int seedBlades}) {
    _knives.clear();
    _wheelAngle = 0.0;
    _wheelTime = 0.0;
    for (int i = 0; i < seedBlades; i++) {
      _knives.add(_EmbeddedKnife(
        angle: -math.pi + i * (2 * math.pi / seedBlades),
        playerIndex: -1,
      ));
    }
    _bonusOrbAngle = 0.65;
  }

  double _angularVelocityAt(double t) {
    final base = 1.45 + (_stage - 1) * 0.25;
    return base * (0.9 + 0.7 * math.sin(t * 1.15) + 0.45 * math.cos(t * 2.4));
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (_isFinished) return;

    setState(() {
      _wheelTime += dt;
      _wheelAngle = _normalizeAngle(_wheelAngle + _angularVelocityAt(_wheelTime) * dt);

      if (_knifeFlying) {
        _knifeY -= _knifeSpeed * dt;
        if (_knifeY <= _wheelCenterY + _wheelRadius) {
          _resolveKnifeImpact();
        }
      }

      if (_clanging) {
        _clangX += _clangVx * dt;
        _clangY += _clangVy * dt;
        _clangVy += 2.6 * dt;
        _clangSpin += 14.0 * dt;
        if (_clangY > 1.08) {
          _clanging = false;
          _advanceTurnAfterThrow();
        }
      }
    });
  }

  void _resolveKnifeImpact() {
    _knifeFlying = false;
    final hitAngle = _normalizeAngle(math.pi / 2 - _wheelAngle);

    final collided = _knives.any(
      (k) => _normalizeAngle(k.angle - hitAngle).abs() < _collisionAngle,
    );

    _moveCount++;
    if (collided) {
      _lives[_activePlayer] = math.max(0, _lives[_activePlayer] - 1);
      _clanging = true;
      _clangX = 0.5;
      _clangY = _wheelCenterY + _wheelRadius;
      _clangVx = (_rng.nextBool() ? 1 : -1) * 0.55;
      _clangVy = -0.35;
      _clangSpin = 0.0;
      _callout = _lives[_activePlayer] == 0
          ? 'CLANG! ${_displayName(_activePlayer, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} eliminated!'
          : 'CLANG! 1 life lost!';
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      return;
    }

    int pts = 1;
    if (_bonusOrbAngle != null &&
        _normalizeAngle(_bonusOrbAngle! - hitAngle).abs() < 0.22) {
      pts += 2;
      _bonusOrbAngle = null;
      _callout = 'ORB HIT! +3 pts!';
    } else {
      _callout = 'CLEAN EMBED! +1 pt';
    }
    _scores[_activePlayer] += pts;
    _knives.add(_EmbeddedKnife(angle: hitAngle, playerIndex: _activePlayer));
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);

    if (_knives.length >= 10) {
      _stage++;
      _scores[_activePlayer] += 2;
      _callout = 'WHEEL CLEARED! +2 Stage Bonus!';
      _setupWheel(seedBlades: math.min(4, _stage + 1));
    }

    _advanceTurnAfterThrow();
  }

  void _advanceTurnAfterThrow() {
    final alive = <int>[
      for (int i = 0; i < _playerCount; i++)
        if (_lives[i] > 0) i,
    ];

    if (alive.isEmpty) {
      final best = _scores.reduce(math.max);
      final tied = _scores.where((s) => s == best).length > 1;
      _finishMatch(winner: tied ? null : _scores.indexOf(best));
      return;
    }

    if (alive.length == 1) {
      final survivor = alive.first;
      final maxOther = <int>[
        for (int i = 0; i < _playerCount; i++)
          if (i != survivor) _scores[i],
      ].fold<int>(0, math.max);
      if (_scores[survivor] > maxOther) {
        _finishMatch(winner: survivor);
        return;
      }
    }

    if (_moveCount >= _maxTurns) {
      final best = _scores.reduce(math.max);
      final tied = _scores.where((s) => s == best).length > 1;
      _finishMatch(winner: tied ? null : _scores.indexOf(best));
      return;
    }

    int next = (_activePlayer + 1) % _playerCount;
    while (_lives[next] <= 0) {
      next = (next + 1) % _playerCount;
    }
    setState(() {
      _activePlayer = next;
      _knifeY = 0.85;
    });
    _maybeScheduleBotThrow();
  }

  void _throwKnife() {
    if (_knifeFlying || _clanging || _isFinished) return;
    _knifeY = 0.85;
    _knifeFlying = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});
  }

  void _maybeScheduleBotThrow() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer == 0 || _isFinished) return;

    // Wait for a clear gap at impact time
    const travelTime = (0.85 - (_wheelCenterY + _wheelRadius)) / _knifeSpeed;
    int checks = 0;
    _botTimer = Timer.periodic(const Duration(milliseconds: 55), (timer) {
      checks++;
      if (!mounted || _isFinished || _knifeFlying || _clanging || _activePlayer == 0) {
        timer.cancel();
        return;
      }

      // Predict wheel angle after travelTime
      final futureVel = _angularVelocityAt(_wheelTime + travelTime * 0.5);
      final predAngle = _normalizeAngle(_wheelAngle + futureVel * travelTime);
      final predHit = _normalizeAngle(math.pi / 2 - predAngle);

      double minSep = math.pi;
      for (final k in _knives) {
        final d = _normalizeAngle(k.angle - predHit).abs();
        if (d < minSep) minSep = d;
      }

      final requiredSep = switch (_difficulty) {
        BotDifficulty.easy => 0.16,
        BotDifficulty.hard => 0.34,
        BotDifficulty.superHard => 0.44,
      };
      final fireChance = switch (_difficulty) {
        BotDifficulty.easy => 0.45,
        BotDifficulty.hard => 0.82,
        BotDifficulty.superHard => 1.0,
      };

      if ((minSep >= requiredSep && _rng.nextDouble() <= fireChance) || checks > 32) {
        timer.cancel();
        _throwKnife();
      }
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Draw match at ${_scores[0]} blades!'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: _playerCount, names: _playerNames, difficulty: _difficulty)} wins with ${_scores[winner]} pts!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.knifeHit,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: List<int>.from(_scores),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.knifeHit);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer > 0;
    final eliminated = <int>{
      for (int i = 0; i < _playerCount; i++)
        if (_lives[i] <= 0) i,
    };

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      eliminatedPlayers: eliminated,
      scoreUnit: 'pts',
      statusBanner: 'Stage $_stage · ${_lives[_activePlayer]} lives · $_callout',
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onChangePlayerCount: (c) => setState(() {
        _playerCount = c;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Center(
        child: AspectRatio(
          aspectRatio: 0.78,
          child: GestureDetector(
            onTap: (!isBotTurn && !_knifeFlying && !_clanging && !_isFinished)
                ? _throwKnife
                : null,
            child: Container(
              decoration: BoxDecoration(
                color: ArcadeColors.bgBoard,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: activeColor.withValues(alpha: 0.4),
                  width: 1.8,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: CustomPaint(
                  painter: _KnifeWheelPainter(
                    wheelCenterY: _wheelCenterY,
                    wheelRadius: _wheelRadius,
                    wheelAngle: _wheelAngle,
                    knives: _knives,
                    bonusOrbAngle: _bonusOrbAngle,
                    knifeFlying: _knifeFlying,
                    knifeY: _knifeY,
                    clanging: _clanging,
                    clangPos: Offset(_clangX, _clangY),
                    clangSpin: _clangSpin,
                    activeColor: activeColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KnifeWheelPainter extends CustomPainter {
  _KnifeWheelPainter({
    required this.wheelCenterY,
    required this.wheelRadius,
    required this.wheelAngle,
    required this.knives,
    required this.bonusOrbAngle,
    required this.knifeFlying,
    required this.knifeY,
    required this.clanging,
    required this.clangPos,
    required this.clangSpin,
    required this.activeColor,
  });

  final double wheelCenterY;
  final double wheelRadius;
  final double wheelAngle;
  final List<_EmbeddedKnife> knives;
  final double? bonusOrbAngle;
  final bool knifeFlying;
  final double knifeY;
  final bool clanging;
  final Offset clangPos;
  final double clangSpin;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final minDim = math.min(w, h);
    final center = Offset(w * 0.5, h * wheelCenterY);
    final r = minDim * wheelRadius;

    // Embedded blades rotating with wheel
    for (final k in knives) {
      final a = k.angle + wheelAngle;
      final c = k.playerIndex < 0
          ? ArcadeColors.textSecondary
          : ArcadeColors.playerColor(k.playerIndex);
      final p1 = center + Offset(math.cos(a) * r * 0.9, math.sin(a) * r * 0.9);
      final p2 = center + Offset(math.cos(a) * (r + 36), math.sin(a) * (r + 36));
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = c
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(p2, 4, Paint()..color = Colors.white);
    }

    // Bonus orb on rim
    if (bonusOrbAngle != null) {
      final a = bonusOrbAngle! + wheelAngle;
      final orbPos = center + Offset(math.cos(a) * (r + 12), math.sin(a) * (r + 12));
      canvas.drawCircle(
        orbPos,
        12,
        Paint()..color = ArcadeColors.amber.withValues(alpha: 0.35),
      );
      canvas.drawCircle(orbPos, 7, Paint()..color = ArcadeColors.amber);
    }

    // Rotating core wheel
    canvas.drawCircle(
      center,
      r * 1.08,
      Paint()..color = ArcadeColors.coral.withValues(alpha: 0.14),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()..color = const Color(0xFF1A2238),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    for (int i = 0; i < 6; i++) {
      final a = wheelAngle + i * (math.pi / 3);
      canvas.drawLine(
        center + Offset(math.cos(a) * r * 0.25, math.sin(a) * r * 0.25),
        center + Offset(math.cos(a) * r * 0.85, math.sin(a) * r * 0.85),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.16)
          ..strokeWidth = 2,
      );
    }
    canvas.drawCircle(center, r * 0.2, Paint()..color = ArcadeColors.coral);

    // Ready or flying blade
    if (!clanging) {
      final bladeTip = Offset(w * 0.5, h * knifeY);
      _drawVerticalBlade(canvas, bladeTip, activeColor);
    } else {
      final cPos = Offset(clangPos.dx * w, clangPos.dy * h);
      canvas.save();
      canvas.translate(cPos.dx, cPos.dy);
      canvas.rotate(clangSpin);
      _drawVerticalBlade(canvas, Offset.zero, ArcadeColors.coral);
      canvas.restore();
    }
  }

  void _drawVerticalBlade(Canvas canvas, Offset tip, Color color) {
    final blade = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - 6, tip.dy + 22)
      ..lineTo(tip.dx + 6, tip.dy + 22)
      ..close();
    canvas.drawPath(blade, Paint()..color = Colors.white);
    canvas.drawRect(
      Rect.fromLTWH(tip.dx - 3.5, tip.dy + 22, 7, 16),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _KnifeWheelPainter oldDelegate) => true;
}

// ===========================================================================
// 7. SHUFFLEBOARD (GameId.shuffleboard)
// ===========================================================================

class _ShufflePuck {
  _ShufflePuck({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.playerIndex,
  });

  double x;
  double y;
  double vx;
  double vy;
  int playerIndex;
  bool offBoard = false;

  double get speed => hypot(vx, vy);
}

class ShuffleboardScreen extends StatefulWidget {
  const ShuffleboardScreen({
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
  State<ShuffleboardScreen> createState() => _ShuffleboardScreenState();
}

class _ShuffleboardScreenState extends State<ShuffleboardScreen>
    with TickerProviderStateMixin {
  final math.Random _rng = math.Random();
  late final Ticker _ticker;

  late bool _vsBot;
  late List<String> _playerNames;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;

  final List<_ShufflePuck> _pucks = <_ShufflePuck>[];
  List<int> _scores = <int>[0, 0];
  List<int> _thrown = <int>[0, 0];
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isSliding = false;
  bool _isFinished = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  int? _winnerIndex;
  String _victorySummary = '';
  String _status = 'Swipe upward to glide puck into 1 / 2 / 3 zones!';

  bool _isDragging = false;
  Offset _dragStart = Offset.zero;
  Offset _dragCurrent = Offset.zero;

  late String _sessionId;
  Timer? _clockTimer;
  Timer? _botTimer;

  static const int _pucksPerPlayer = 4;
  static const double _puckRadius = 0.045;
  static const double _alleyLeft = 0.16;
  static const double _alleyRight = 0.84;
  static const double _farEdge = 0.08;
  static const double _foulLine = 0.62;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _initFromConfig();
    _startClock();
    widget.cache.markGameOpened(GameId.shuffleboard);
  }

  void _initFromConfig() {
    final cfg = _resolveSportsConfig(
      meta: GameCatalog.byId(GameId.shuffleboard),
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = cfg.vsBot;
    _playerNames = cfg.playerNames;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _resetMatchState();
  }

  void _resetMatchState() {
    _botTimer?.cancel();
    _difficulty = _nextDifficulty;
    _sessionId = 'shuffle_${DateTime.now().millisecondsSinceEpoch}';
    _pucks.clear();
    _scores = <int>[0, 0];
    _thrown = <int>[0, 0];
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isSliding = false;
    _isFinished = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _winnerIndex = null;
    _victorySummary = '';
    _isDragging = false;
    _status = 'Slide puck into 1, 2, or 3 zones — don\'t overshoot!';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      _elapsedSeconds++;
    });
  }

  int _zonePointsForY(double y) {
    if (y < _farEdge) return 0;
    if (y < 0.21) return 3;
    if (y < 0.34) return 2;
    if (y < 0.48) return 1;
    return 0;
  }

  Duration _lastTick = Duration.zero;
  void _onTick(Duration elapsed) {
    final dt = (_lastTick == Duration.zero)
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastTick = elapsed;
    if (!_isSliding || _isFinished) return;

    const substeps = 4;
    final subDt = dt / substeps;
    bool anyMoving = false;

    for (int step = 0; step < substeps; step++) {
      for (final p in _pucks) {
        if (p.offBoard) continue;
        final spd = p.speed;
        if (spd > 0.004) {
          anyMoving = true;
          p.x += p.vx * subDt;
          p.y += p.vy * subDt;

          final decel = 0.85 * subDt;
          final nextSpd = math.max(0.0, spd - decel);
          if (nextSpd <= 0.006) {
            p.vx = 0;
            p.vy = 0;
          } else {
            final scale = nextSpd / spd;
            p.vx *= scale;
            p.vy *= scale;
          }

          if (p.x < _alleyLeft + _puckRadius * 0.5 ||
              p.x > _alleyRight - _puckRadius * 0.5 ||
              p.y < _farEdge) {
            p.offBoard = true;
            p.vx = 0;
            p.vy = 0;
            ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
          }
        }
      }

      // Elastic puck-to-puck collisions
      for (int i = 0; i < _pucks.length; i++) {
        final a = _pucks[i];
        if (a.offBoard) continue;
        for (int j = i + 1; j < _pucks.length; j++) {
          final b = _pucks[j];
          if (b.offBoard) continue;
          final dx = b.x - a.x;
          final dy = b.y - a.y;
          final dist = hypot(dx, dy);
          final minDist = _puckRadius * 2;
          if (dist > 0 && dist < minDist) {
            final nx = dx / dist;
            final ny = dy / dist;
            final overlap = (minDist - dist) * 0.51;
            a.x -= nx * overlap;
            a.y -= ny * overlap;
            b.x += nx * overlap;
            b.y += ny * overlap;

            final rvx = b.vx - a.vx;
            final rvy = b.vy - a.vy;
            final velAlongNormal = rvx * nx + rvy * ny;
            if (velAlongNormal < 0) {
              const e = 0.90;
              final imp = -(1 + e) * velAlongNormal * 0.5;
              a.vx -= imp * nx;
              a.vy -= imp * ny;
              b.vx += imp * nx;
              b.vy += imp * ny;
              ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
              ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
            }
          }
        }
      }
    }

    setState(_recomputeScores);

    if (!anyMoving) {
      _onSlideSettled();
    }
  }

  void _recomputeScores() {
    final s = <int>[0, 0];
    for (final p in _pucks) {
      if (p.offBoard) continue;
      s[p.playerIndex] += _zonePointsForY(p.y);
    }
    _scores = s;
  }

  void _onSlideSettled() {
    _isSliding = false;
    // Remove pucks short of foul line
    for (final p in _pucks) {
      if (!p.offBoard && p.y > _foulLine) {
        p.offBoard = true;
      }
    }
    _recomputeScores();

    if (_thrown[0] >= _pucksPerPlayer && _thrown[1] >= _pucksPerPlayer) {
      int? winner;
      if (_scores[0] > _scores[1]) {
        winner = 0;
      } else if (_scores[1] > _scores[0]) {
        winner = 1;
      }
      _finishMatch(winner: winner);
      return;
    }

    setState(() {
      _activePlayer = 1 - _activePlayer;
      _status = _vsBot && _activePlayer == 1
          ? 'Bot is lining up its puck...'
          : 'Your turn! ${_pucksPerPlayer - _thrown[_activePlayer]} pucks left';
    });
    _maybeScheduleBotSlide();
  }

  void _slidePuck(double vx, double vy) {
    if (_isSliding || _isFinished) return;
    _pucks.add(_ShufflePuck(
      x: 0.5,
      y: 0.87,
      vx: vx,
      vy: vy,
      playerIndex: _activePlayer,
    ));
    _thrown[_activePlayer]++;
    _moveCount++;
    _isSliding = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});
  }

  void _maybeScheduleBotSlide() {
    _botTimer?.cancel();
    if (!_vsBot || _activePlayer != 1 || _isFinished) return;
    _botTimer = Timer(const Duration(milliseconds: 580), () {
      if (!mounted || _isFinished || _isSliding || _activePlayer != 1) return;
      final p0High = _pucks
          .where((p) => !p.offBoard && p.playerIndex == 0 && _zonePointsForY(p.y) >= 2)
          .toList();

      double targetX = 0.5 + (_rng.nextDouble() - 0.5) * 0.24;
      double targetY = 0.15;
      double extraSpd = 0.0;

      if (_difficulty != BotDifficulty.easy && p0High.isNotEmpty) {
        // Aim to bump opponent's high-value puck off the far edge!
        final victim = p0High.first;
        targetX = victim.x;
        targetY = victim.y;
        extraSpd = _difficulty == BotDifficulty.superHard ? 0.24 : 0.16;
      } else if (_difficulty == BotDifficulty.easy) {
        targetY = 0.30;
      }

      final dx = targetX - 0.5;
      final dy = targetY - 0.87;
      final dist = hypot(dx, dy);
      // v = sqrt(2 * 0.85 * dist)
      final idealSpeed = math.sqrt(2 * 0.85 * dist) + extraSpd;

      final sigmaAng = switch (_difficulty) {
        BotDifficulty.easy => 0.16,
        BotDifficulty.hard => 0.06,
        BotDifficulty.superHard => 0.018,
      };
      final sigmaSpd = switch (_difficulty) {
        BotDifficulty.easy => 0.24,
        BotDifficulty.hard => 0.075,
        BotDifficulty.superHard => 0.022,
      };

      final ang = math.atan2(dy, dx) + _gaussianNoise(_rng, sigmaAng);
      final spd = (idealSpeed + _gaussianNoise(_rng, sigmaSpd)).clamp(0.55, 1.75);
      _slidePuck(math.cos(ang) * spd, math.sin(ang) * spd);
    });
  }

  Future<void> _finishMatch({required int? winner}) async {
    _botTimer?.cancel();
    final summary = winner == null
        ? 'Draw match at ${_scores[0]} pts!'
        : '${_displayName(winner, vsBot: _vsBot, playerCount: 2, names: _playerNames, difficulty: _difficulty)} wins ${_scores[winner]} - ${_scores[1 - winner]}!';

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _victorySummary = summary;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner == 1 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNew = await widget.cache.recordResult(
      gameId: GameId.shuffleboard,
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
    setState(() => _isNewHighScore = isNew);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.shuffleboard);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final isBotTurn = _vsBot && _activePlayer == 1;

    return GameShell(
      meta: meta,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      cache: widget.cache,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      scoreUnit: 'pts',
      statusBanner: _status,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _victorySummary,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onRestart: () => setState(_resetMatchState),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _resetMatchState();
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Center(
        child: AspectRatio(
          aspectRatio: 0.66,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              return GestureDetector(
                onPanStart: (!isBotTurn && !_isSliding && !_isFinished)
                    ? (d) {
                        setState(() {
                          _isDragging = true;
                          _dragStart = d.localPosition;
                          _dragCurrent = d.localPosition;
                        });
                      }
                    : null,
                onPanUpdate: _isDragging
                    ? (d) => setState(() => _dragCurrent = d.localPosition)
                    : null,
                onPanEnd: _isDragging
                    ? (details) {
                        final delta = _dragCurrent - _dragStart;
                        setState(() => _isDragging = false);
                        if (delta.distance < 14) return;
                        final dirVec = delta.dy < -10 ? delta : -delta;
                        if (dirVec.dy >= -8) return;
                        final flickSpd = details.velocity.pixelsPerSecond.distance;
                        final distNorm = (dirVec.distance / (h * 0.28)).clamp(0.3, 1.0);
                        final spd = math.max(
                          0.62 + distNorm * 1.05,
                          (flickSpd / (h * 1.15)).clamp(0.6, 1.68),
                        ).clamp(0.62, 1.72);
                        final ang = math.atan2(dirVec.dy, dirVec.dx);
                        _slidePuck(math.cos(ang) * spd, math.sin(ang) * spd);
                      }
                    : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.4),
                      width: 1.8,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: CustomPaint(
                      size: Size(w, h),
                      painter: _ShuffleboardPainter(
                        pucks: _pucks,
                        puckRadius: _puckRadius,
                        alleyLeft: _alleyLeft,
                        alleyRight: _alleyRight,
                        farEdge: _farEdge,
                        foulLine: _foulLine,
                        activePlayer: _activePlayer,
                        showReadyPuck: !_isSliding && !_isFinished,
                        isDragging: _isDragging,
                        dragStart: _dragStart,
                        dragCurrent: _dragCurrent,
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

class _ShuffleboardPainter extends CustomPainter {
  _ShuffleboardPainter({
    required this.pucks,
    required this.puckRadius,
    required this.alleyLeft,
    required this.alleyRight,
    required this.farEdge,
    required this.foulLine,
    required this.activePlayer,
    required this.showReadyPuck,
    required this.isDragging,
    required this.dragStart,
    required this.dragCurrent,
  });

  final List<_ShufflePuck> pucks;
  final double puckRadius;
  final double alleyLeft;
  final double alleyRight;
  final double farEdge;
  final double foulLine;
  final int activePlayer;
  final bool showReadyPuck;
  final bool isDragging;
  final Offset dragStart;
  final Offset dragCurrent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final left = alleyLeft * w;
    final right = alleyRight * w;
    final laneW = right - left;

    // Alley deck
    canvas.drawRect(
      Rect.fromLTWH(left, farEdge * h, laneW, (1.0 - farEdge) * h),
      Paint()..color = const Color(0xFF141D31),
    );

    // Scoring zones 3, 2, 1
    _drawZone(canvas, left, laneW, farEdge * h, 0.21 * h, '3', ArcadeColors.amber);
    _drawZone(canvas, left, laneW, 0.21 * h, 0.34 * h, '2', ArcadeColors.cyan);
    _drawZone(canvas, left, laneW, 0.34 * h, 0.48 * h, '1', ArcadeColors.emerald);

    // Foul line
    canvas.drawLine(
      Offset(left, foulLine * h),
      Offset(right, foulLine * h),
      Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.55)
        ..strokeWidth = 2,
    );

    // Side rails
    final railPaint = Paint()
      ..color = ArcadeColors.borderBright
      ..strokeWidth = 2;
    canvas.drawLine(Offset(left, farEdge * h), Offset(left, h), railPaint);
    canvas.drawLine(Offset(right, farEdge * h), Offset(right, h), railPaint);
    canvas.drawLine(
      Offset(left, farEdge * h),
      Offset(right, farEdge * h),
      Paint()
        ..color = ArcadeColors.coral
        ..strokeWidth = 2.4,
    );

    // Pucks
    final pr = puckRadius * w;
    for (final p in pucks) {
      if (p.offBoard) continue;
      _drawPuck(
        canvas,
        Offset(p.x * w, p.y * h),
        pr,
        ArcadeColors.playerColor(p.playerIndex),
      );
    }

    if (showReadyPuck) {
      final readyPos = Offset(w * 0.5, h * 0.87);
      final c = ArcadeColors.playerColor(activePlayer);
      _drawPuck(canvas, readyPos, pr, c);
      if (isDragging) {
        final delta = dragCurrent - dragStart;
        final dir = delta.dy < -10 ? delta : -delta;
        if (dir.dy < -10 && dir.distance > 12) {
          final norm = dir / dir.distance;
          for (int i = 1; i <= 4; i++) {
            canvas.drawCircle(
              readyPos + Offset(norm.dx * i * 24, norm.dy * i * 24),
              3,
              Paint()..color = c.withValues(alpha: 0.85 - i * 0.16),
            );
          }
        }
      }
    }
  }

  void _drawZone(
    Canvas canvas,
    double left,
    double laneW,
    double top,
    double bottom,
    String label,
    Color color,
  ) {
    canvas.drawRect(
      Rect.fromLTRB(left, top, left + laneW, bottom),
      Paint()..color = color.withValues(alpha: 0.14),
    );
    canvas.drawLine(
      Offset(left, bottom),
      Offset(left + laneW, bottom),
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..strokeWidth = 1.6,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color.withValues(alpha: 0.75),
          fontSize: 22,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(left + laneW / 2 - tp.width / 2, (top + bottom) / 2 - tp.height / 2),
    );
  }

  void _drawPuck(Canvas canvas, Offset center, double r, Color color) {
    canvas.drawCircle(
      center,
      r * 1.18,
      Paint()..color = color.withValues(alpha: 0.25),
    );
    canvas.drawCircle(center, r, Paint()..color = color);
    canvas.drawCircle(
      center,
      r * 0.58,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      center,
      r * 0.34,
      Paint()..color = ArcadeColors.bgDeep,
    );
  }

  @override
  bool shouldRepaint(covariant _ShuffleboardPainter oldDelegate) => true;
}
