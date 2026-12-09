import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'chain_reaction_engine.dart';

class ChainReactionScreen extends StatefulWidget {
  const ChainReactionScreen({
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
  State<ChainReactionScreen> createState() => _ChainReactionScreenState();
}

class _ChainReactionScreenState extends State<ChainReactionScreen>
    with TickerProviderStateMixin {
  late ChainReactionEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];
  bool _isNewHighScore = false;

  late final AnimationController _idleOrbitController;
  late final AnimationController _waveController;

  ExplosionWave? _activeWave;
  bool _isAnimatingCascade = false;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _idleOrbitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    );

    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.chainReaction);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = ChainReactionEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.chainReaction);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = ChainReactionEngine(
        playerCount: _vsBot ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      );
      _sessionId = 'cr_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _idleOrbitController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot &&
        !_engine.isFinished &&
        !_isAnimatingCascade &&
        _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished || _isAnimatingCascade) return;
        final pt = _engine.chooseBotCell(_difficulty);
        if (pt != null) {
          _handleCellTap(pt.x, pt.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveToCache() async {
    final counts = _engine.playerOrbCounts();
    if (_engine.isFinished && counts.isNotEmpty) {
      _isNewHighScore = counts[0] > widget.cache.statsFor(GameId.chainReaction).highScore &&
          counts[0] > 0;
    }
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.chainReaction,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: counts,
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _handleCellTap(int r, int c, {bool fromBot = false}) async {
    if (_isAnimatingCascade || _engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.canPlace(r, c)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    var wave = _engine.placeOrb(r, c);
    setState(() {});

    if (wave != null) {
      _isAnimatingCascade = true;
      int guard = 0;
      while (wave != null && mounted && guard < 200) {
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
        ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
        setState(() => _activeWave = wave);
        await _waveController.forward(from: 0);
        if (!mounted) return;
        wave = _engine.stepExplosionWave(wave);
        setState(() => _activeWave = null);
        guard++;
      }
      _isAnimatingCascade = false;
    }

    if (_engine.isFinished && mounted) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      setState(() => _showVictoryOverlay = true);
    }
    await _saveToCache();
    _maybeTriggerBotTurn();
  }

  void _handleUndo() {
    if (_isAnimatingCascade) return;
    _botTimer?.cancel();
    if (_engine.undo()) {
      setState(() {});
      _saveToCache();
    }
  }

  void _handleRestart({int? newPlayerCount, bool? nextVsBot}) {
    if (_isAnimatingCascade) return;
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(playerCount: _vsBot ? 2 : newPlayerCount);
      _sessionId = 'cr_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _activeWave = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveToCache();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.chainReaction);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: _engine.playerCount,
      scores: _engine.playerOrbCounts(),
      eliminatedPlayers: _engine.eliminatedPlayers(),
      scoreUnit: ' orbs',
      statusBanner: _engine.isFinished
          ? null
          : isBotThinking
              ? 'Bot (${_difficulty.label}) is charging an orb...'
              : 'Tap any empty or own cell to charge',
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex != null
          ? 'All rival orbs converted in ${_engine.moveCount} moves!'
          : 'Match ended.',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo && !_isAnimatingCascade ? _handleUndo : null,
      onChangePlayerCount: (count) => _handleRestart(newPlayerCount: count),
      board: AspectRatio(
        aspectRatio: _engine.cols / _engine.rows,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          decoration: BoxDecoration(
            color: ArcadeColors.bgBoard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: activeColor.withValues(alpha: 0.65),
              width: 2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: activeColor.withValues(alpha: 0.16),
                blurRadius: 24,
                spreadRadius: 1,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cellW = constraints.maxWidth / _engine.cols;
                final cellH = constraints.maxHeight / _engine.rows;

                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // Grid cells
                    Column(
                      children: List<Widget>.generate(_engine.rows, (r) {
                        return Expanded(
                          child: Row(
                            children: List<Widget>.generate(_engine.cols, (c) {
                              final cell = _engine.grid[r][c];
                              final mass = _engine.criticalMass(r, c);
                              final playable = _engine.canPlace(r, c) &&
                                  !_isAnimatingCascade;
                              final cellColor = cell.owner != null
                                  ? ArcadeColors.playerColor(cell.owner!)
                                  : activeColor;

                              return Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: playable
                                      ? () => _handleCellTap(r, c)
                                      : null,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: activeColor.withValues(
                                          alpha: 0.16,
                                        ),
                                        width: 0.75,
                                      ),
                                      color: cell.owner != null
                                          ? cellColor.withValues(alpha: 0.06)
                                          : Colors.transparent,
                                    ),
                                    child: cell.count > 0
                                        ? AnimatedBuilder(
                                            animation: _idleOrbitController,
                                            builder: (context, _) {
                                              return CustomPaint(
                                                painter: _OrbClusterPainter(
                                                  count: cell.count,
                                                  criticalMass: mass,
                                                  color: cellColor,
                                                  phase: _idleOrbitController
                                                      .value,
                                                ),
                                              );
                                            },
                                          )
                                        : null,
                                  ),
                                ),
                              );
                            }),
                          ),
                        );
                      }),
                    ),
                    // Flying explosion orbs overlay
                    if (_activeWave != null)
                      IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _waveController,
                          builder: (context, _) {
                            return CustomPaint(
                              painter: _ExplosionWavePainter(
                                wave: _activeWave!,
                                t: Curves.easeOutCubic
                                    .transform(_waveController.value),
                                cellW: cellW,
                                cellH: cellH,
                              ),
                              size: Size.infinite,
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbClusterPainter extends CustomPainter {
  _OrbClusterPainter({
    required this.count,
    required this.criticalMass,
    required this.color,
    required this.phase,
  });

  final int count;
  final int criticalMass;
  final Color color;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final minSide = math.min(size.width, size.height);
    final orbRadius = minSide * 0.21;
    final unstable = count >= criticalMass - 1;
    final jitter = unstable
        ? Offset(
            math.sin(phase * math.pi * 16) * 1.8,
            math.cos(phase * math.pi * 14) * 1.8,
          )
        : Offset.zero;

    if (unstable) {
      final pulsePaint = Paint()
        ..color = color.withValues(
            alpha: 0.14 + 0.12 * math.sin(phase * math.pi * 6).abs())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawCircle(center, minSide * 0.36, pulsePaint);
    }

    final offsets = <Offset>[];
    final angle = phase * math.pi * 2 * (unstable ? 1.8 : 1.0);
    if (count == 1) {
      offsets.add(
        Offset(0, math.sin(phase * math.pi * 4) * minSide * 0.04) + jitter,
      );
    } else if (count == 2) {
      final dist = minSide * 0.16;
      offsets.add(
        Offset(math.cos(angle) * dist, math.sin(angle) * dist) + jitter,
      );
      offsets.add(
        Offset(-math.cos(angle) * dist, -math.sin(angle) * dist) + jitter,
      );
    } else {
      final shown = math.min(count, 4);
      final dist = minSide * 0.19;
      for (int i = 0; i < shown; i++) {
        final a = angle + (i * math.pi * 2 / shown);
        offsets.add(Offset(math.cos(a) * dist, math.sin(a) * dist) + jitter);
      }
    }

    for (final off in offsets) {
      final pos = center + off;
      final glow = Paint()
        ..color = color.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawCircle(pos, orbRadius * 1.15, glow);

      final sphere = Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: <Color>[
            Colors.white.withValues(alpha: 0.92),
            color,
            Color.lerp(color, Colors.black, 0.45)!,
          ],
          stops: const <double>[0.0, 0.42, 1.0],
        ).createShader(Rect.fromCircle(center: pos, radius: orbRadius));
      canvas.drawCircle(pos, orbRadius, sphere);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbClusterPainter oldDelegate) =>
      oldDelegate.count != count ||
      oldDelegate.criticalMass != criticalMass ||
      oldDelegate.color != color ||
      oldDelegate.phase != phase;
}

class _ExplosionWavePainter extends CustomPainter {
  _ExplosionWavePainter({
    required this.wave,
    required this.t,
    required this.cellW,
    required this.cellH,
  });

  final ExplosionWave wave;
  final double t;
  final double cellW;
  final double cellH;

  @override
  void paint(Canvas canvas, Size size) {
    final orbRadius = math.min(cellW, cellH) * 0.2;

    // Expanding shockwave rings from exploding cells
    for (final src in wave.sources) {
      final center = Offset((src.y + 0.5) * cellW, (src.x + 0.5) * cellH);
      final ringPaint = Paint()
        ..color = Colors.white.withValues(alpha: (1.0 - t) * 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * (1.0 - t * 0.5);
      canvas.drawCircle(
        center,
        math.min(cellW, cellH) * (0.25 + 0.65 * t),
        ringPaint,
      );
    }

    // Flying orbs
    for (final tr in wave.transfers) {
      final start = Offset((tr.fromCol + 0.5) * cellW, (tr.fromRow + 0.5) * cellH);
      final end = Offset((tr.toCol + 0.5) * cellW, (tr.toRow + 0.5) * cellH);
      final pos = Offset.lerp(start, end, t)!;
      final color = ArcadeColors.playerColor(tr.player);

      final glow = Paint()
        ..color = color.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawCircle(pos, orbRadius * 1.3, glow);

      final body = Paint()..color = color;
      canvas.drawCircle(pos, orbRadius, body);
      canvas.drawCircle(
        pos + Offset(-orbRadius * 0.25, -orbRadius * 0.25),
        orbRadius * 0.3,
        Paint()..color = Colors.white.withValues(alpha: 0.8),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ExplosionWavePainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.wave != wave;
}
