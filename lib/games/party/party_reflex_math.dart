import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import '../../core/widgets/privacy_curtain.dart';
import 'party_shared.dart';

// =============================================================================
// 5. TAP TUG-OF-WAR (GameId.fastTap) — True 2P Simultaneous Split-Screen
// =============================================================================

class FastTapScreen extends StatefulWidget {
  const FastTapScreen({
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
  State<FastTapScreen> createState() => _FastTapScreenState();
}

class _FastTapScreenState extends State<FastTapScreen> {
  static const int _winMargin = 22;

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  int _p1Taps = 0;
  int _p2Taps = 0;
  int _balance = 0; // +winMargin => P1 wins; -winMargin => P2/Bot wins
  int _countdown = 3;
  bool _running = false;
  bool _finished = false;
  int? _winnerIndex;
  int _elapsedSeconds = 0;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _countdownTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished || !_running) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.fastTap);
  }

  void _initMatch({bool? nextVsBot}) {
    _countdownTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.fastTap,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _p1Taps = 0;
    _p2Taps = 0;
    _balance = 0;
    _countdown = 3;
    _running = false;
    _finished = false;
    _winnerIndex = null;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'fasttap_${DateTime.now().millisecondsSinceEpoch}';
    _startCountdown();
  }

  void _restartMatch({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(nextVsBot: nextVsBot ?? _vsBot);
    });
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 650), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_countdown > 1) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
        setState(() => _countdown--);
      } else {
        t.cancel();
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        setState(() {
          _countdown = 0;
          _running = true;
        });
        _startBotLoop();
      }
    });
  }

  void _startBotLoop() {
    _botTimer?.cancel();
    if (!_vsBot || !_running || _finished) return;
    final int baseMs = switch (_difficulty) {
      BotDifficulty.easy => 245,
      BotDifficulty.hard => 138,
      BotDifficulty.superHard => 92,
    };
    void scheduleNext() {
      final jitter = _rng.nextInt(32) - 16;
      _botTimer = Timer(Duration(milliseconds: (baseMs + jitter).clamp(65, 360)), () {
        if (!mounted || !_running || _finished) return;
        _registerTap(1);
        if (_running && !_finished) scheduleNext();
      });
    }
    scheduleNext();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _countdownTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  Future<void> _registerTap(int playerIndex) async {
    if (!_running || _finished) return;
    setState(() {
      if (playerIndex == 0) {
        _p1Taps++;
        _balance++;
      } else {
        _p2Taps++;
        _balance--;
      }
    });
    if (playerIndex == 0) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    }

    if (_balance >= _winMargin || _balance <= -_winMargin) {
      _running = false;
      _finished = true;
      _botTimer?.cancel();
      _winnerIndex = _balance >= _winMargin ? 0 : 1;
      setState(() => _showVictoryOverlay = true);
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.fastTap,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        difficulty: _difficulty,
        moveCount: _p1Taps + _p2Taps,
        scores: <int>[_p1Taps, _p2Taps],
        winnerIndex: _winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isHigh);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.fastTap);
    final p1Name = PartyHelpers.playerName(
      0,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final p2Name = PartyHelpers.playerName(
      1,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final p1Progress =
        ((_balance + _winMargin) / (_winMargin * 2)).clamp(0.0, 1.0);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      activePlayer: _balance >= 0 ? 0 : 1,
      playerCount: 2,
      scores: <int>[_p1Taps, _p2Taps],
      scoreUnit: ' taps',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _p1Taps + _p2Taps,
      isFinished: _finished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: _winnerIndex == null
          ? 'Draw!'
          : '${_winnerIndex == 0 ? p1Name : p2Name} overpowered the laser bar ($_p1Taps vs $_p2Taps taps)!',
      statusBanner: _running
          ? 'MASH YOUR SIDE TO PUSH THE LASER!'
          : _finished
              ? null
              : 'GET READY · $_countdown',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          decoration: BoxDecoration(
            color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: ArcadeColors.borderSubtle, width: 1.4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              // TOP HALF: Player 2 / Bot (rotated 180 deg in Pass & Play)
              Expanded(
                child: RotatedBox(
                  quarterTurns: _vsBot ? 0 : 2,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _vsBot ? null : (_) => _registerTap(1),
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            ArcadeColors.coral.withValues(alpha: 0.24),
                            ArcadeColors.coral.withValues(alpha: 0.06),
                          ],
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            _vsBot
                                ? Icons.smart_toy_rounded
                                : Icons.touch_app_rounded,
                            size: 36,
                            color: ArcadeColors.coral,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            p2Name.toUpperCase(),
                            style: const TextStyle(
                              color: ArcadeColors.coral,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$_p2Taps TAPS',
                            style: const TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (!_vsBot)
                            const Text(
                              'TAP RAPIDLY!',
                              style: TextStyle(
                                color: ArcadeColors.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // CENTER LASER TUG-OF-WAR BAR
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: ArcadeColors.bgDeep,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        final markerX = (w - 18) * (1.0 - p1Progress);
                        return Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            Container(
                              height: 18,
                              width: w,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                gradient: const LinearGradient(
                                  colors: <Color>[
                                    ArcadeColors.coral,
                                    ArcadeColors.bgElevated,
                                    ArcadeColors.cyan,
                                  ],
                                ),
                                border: Border.all(
                                    color: ArcadeColors.borderBright),
                              ),
                            ),
                            Positioned(
                              left: w / 2 - 1,
                              child: Container(
                                width: 2,
                                height: 22,
                                color: Colors.white.withValues(alpha: 0.4),
                              ),
                            ),
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 55),
                              left: markerX,
                              child: Container(
                                width: 18,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  boxShadow: const <BoxShadow>[
                                    BoxShadow(
                                      color: Colors.white70,
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _running
                          ? 'PUSH TO THE EDGE (±$_winMargin)'
                          : _finished
                              ? 'MATCH COMPLETE!'
                              : 'STARTING IN $_countdown...',
                      style: const TextStyle(
                        color: ArcadeColors.amber,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ],
                ),
              ),

              // BOTTOM HALF: Player 1
              Expanded(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _registerTap(0),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: <Color>[
                          ArcadeColors.cyan.withValues(alpha: 0.24),
                          ArcadeColors.cyan.withValues(alpha: 0.06),
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.touch_app_rounded,
                          size: 38,
                          color: ArcadeColors.cyan,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          p1Name.toUpperCase(),
                          style: const TextStyle(
                            color: ArcadeColors.cyan,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$_p1Taps TAPS',
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Text(
                          'TAP RAPIDLY!',
                          style: TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 6. FLASH GRID (GameId.memoryChallenge)
// =============================================================================

enum _FlashPhase { preview, recall, feedback, finished }

class MemoryChallengeScreen extends StatefulWidget {
  const MemoryChallengeScreen({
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
  State<MemoryChallengeScreen> createState() => _MemoryChallengeScreenState();
}

class _MemoryChallengeScreenState extends State<MemoryChallengeScreen> {
  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  int _activePlayer = 0;
  int _turnIndex = 0;
  int _totalTurns = 6;
  int _moveCount = 0;
  int _elapsedSeconds = 0;

  int _gridSize = 4;
  int _targetCount = 3;
  Set<int> _targets = <int>{};
  Set<int> _picked = <int>{};
  int? _wrongTile;

  _FlashPhase _phase = _FlashPhase.preview;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _phaseTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _FlashPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.memoryChallenge);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _phaseTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.memoryChallenge,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 4);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _turnIndex = 0;
    _totalTurns = _playerCount * 3;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'flash_${DateTime.now().millisecondsSinceEpoch}';
    _setupRound();
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  void _setupRound() {
    _phaseTimer?.cancel();
    _botTimer?.cancel();

    final roundTier = _turnIndex ~/ _playerCount; // 0, 1, 2
    _gridSize = roundTier >= 2 ? 5 : 4;
    _targetCount = switch (roundTier) {
      0 => 4,
      1 => 5,
      _ => 7,
    };

    final totalCells = _gridSize * _gridSize;
    final indices = List<int>.generate(totalCells, (i) => i)..shuffle(_rng);
    _targets = indices.take(_targetCount).toSet();
    _picked = <int>{};
    _wrongTile = null;
    _phase = _FlashPhase.preview;

    _phaseTimer = Timer(const Duration(milliseconds: 1300), () {
      if (!mounted || _phase != _FlashPhase.preview) return;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
      setState(() => _phase = _FlashPhase.recall);
      if (_vsBot && _activePlayer == 1) {
        _runBotRecall();
      }
    });
  }

  void _runBotRecall() {
    _botTimer?.cancel();
    final double accuracy = switch (_difficulty) {
      BotDifficulty.easy => 0.62,
      BotDifficulty.hard => 0.85,
      BotDifficulty.superHard => 0.96,
    };
    final totalCells = _gridSize * _gridSize;
    final nonTargets = List<int>.generate(totalCells, (i) => i)
        .where((i) => !_targets.contains(i))
        .toList()
      ..shuffle(_rng);
    final remainingTargets = _targets.toList()..shuffle(_rng);

    int step = 0;
    _botTimer = Timer.periodic(const Duration(milliseconds: 360), (t) {
      if (!mounted || _phase != _FlashPhase.recall) {
        t.cancel();
        return;
      }
      if (step >= remainingTargets.length) {
        t.cancel();
        return;
      }
      final hit = _rng.nextDouble() < accuracy;
      final cell = hit ? remainingTargets[step] : nonTargets.first;
      step++;
      _handleTileTap(cell, fromBot: true);
    });
  }

  void _handleTileTap(int index, {bool fromBot = false}) {
    if (_phase != _FlashPhase.recall) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;
    if (_picked.contains(index)) return;

    _moveCount++;
    if (_targets.contains(index)) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _picked.add(index);
        _scores[_activePlayer]++;
      });
      if (_picked.length == _targets.length) {
        _scores[_activePlayer] += 2; // Perfect clear bonus
        _endTurn();
      }
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _wrongTile = index;
      });
      _endTurn();
    }
  }

  void _endTurn() {
    _botTimer?.cancel();
    _phaseTimer?.cancel();
    setState(() => _phase = _FlashPhase.feedback);

    _phaseTimer = Timer(const Duration(milliseconds: 850), () async {
      if (!mounted) return;
      _turnIndex++;
      if (_turnIndex >= _totalTurns) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _phase = _FlashPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.memoryChallenge,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _activePlayer = (_activePlayer + 1) % _playerCount;
          _setupRound();
        });
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _phaseTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.memoryChallenge);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final winner = PartyHelpers.computeTopScorer(_scores);

    final String banner;
    if (_phase == _FlashPhase.preview) {
      banner = '$activeName: MEMORIZE $_targetCount TILES!';
    } else if (_phase == _FlashPhase.recall) {
      banner = _vsBot && _activePlayer == 1
          ? 'Bot recalling tiles...'
          : '$activeName: TAP $_targetCount TILES (${_picked.length}/$_targetCount)';
    } else if (_phase == _FlashPhase.feedback) {
      banner = _wrongTile == null ? 'PERFECT CLEAR (+2 BONUS)!' : 'MISSED TILE!';
    } else {
      banner = 'Match Complete';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _FlashPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _phase == _FlashPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: AspectRatio(
          aspectRatio: 1,
          child: PartyCardFrame(
            accentColor: activeColor,
            padding: const EdgeInsets.all(14),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _gridSize,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: _gridSize * _gridSize,
              itemBuilder: (context, idx) {
                final isTarget = _targets.contains(idx);
                final isPicked = _picked.contains(idx);
                final isWrong = _wrongTile == idx;

                final bool litPreview =
                    _phase == _FlashPhase.preview && isTarget;
                final bool litRecall = isPicked;
                final bool litMissed =
                    _phase == _FlashPhase.feedback && isTarget && !isPicked;

                Color fill = ArcadeColors.bgElevated;
                Color border = ArcadeColors.borderSubtle;
                if (isWrong) {
                  fill = ArcadeColors.coral.withValues(alpha: 0.7);
                  border = ArcadeColors.coral;
                } else if (litPreview) {
                  fill = activeColor.withValues(alpha: 0.78);
                  border = activeColor;
                } else if (litRecall) {
                  fill = ArcadeColors.emerald.withValues(alpha: 0.72);
                  border = ArcadeColors.emerald;
                } else if (litMissed) {
                  fill = ArcadeColors.amber.withValues(alpha: 0.42);
                  border = ArcadeColors.amber;
                }

                return GestureDetector(
                  onTap: () => _handleTileTap(idx),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border, width: 1.5),
                      boxShadow: (litPreview || litRecall)
                          ? <BoxShadow>[
                              BoxShadow(
                                color: border.withValues(alpha: 0.45),
                                blurRadius: 12,
                              ),
                            ]
                          : const <BoxShadow>[],
                    ),
                    child: isWrong
                        ? const Icon(Icons.close_rounded,
                            color: Colors.white, size: 22)
                        : (litRecall
                            ? const Icon(Icons.bolt_rounded,
                                color: Colors.white, size: 22)
                            : null),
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

// =============================================================================
// 8. HOT & COLD NUMBER HUNT (GameId.numberGuess)
// =============================================================================

enum _NumPhase { curtainPick, pickSecret, guess, botGuessing, finished }

class _GuessEntry {
  const _GuessEntry(this.value, this.hint, this.tempLabel, this.color);
  final int value;
  final String hint;
  final String tempLabel;
  final Color color;
}

class NumberGuessScreen extends StatefulWidget {
  const NumberGuessScreen({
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
  State<NumberGuessScreen> createState() => _NumberGuessScreenState();
}

class _NumberGuessScreenState extends State<NumberGuessScreen> {
  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  // Match runs 2 halves:
  // Half 0: Setter = P2 (or Bot), Guesser = P1
  // Half 1: Setter = P1, Guesser = P2 (or Bot)
  int _half = 0;
  int _secret = 50;
  int _pickerValue = 50;
  int _guessSlider = 50;
  int _minBound = 1;
  int _maxBound = 100;
  final List<_GuessEntry> _history = <_GuessEntry>[];
  List<int> _guessesTaken = <int>[0, 0];
  List<int> _scores = <int>[0, 0];

  int _moveCount = 0;
  int _elapsedSeconds = 0;
  _NumPhase _phase = _NumPhase.curtainPick;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _NumPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.numberGuess);
  }

  void _initMatch({bool? nextVsBot}) {
    _botTimer?.cancel();
    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.numberGuess,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _half = 0;
    _guessesTaken = <int>[0, 0];
    _scores = <int>[0, 0];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'numguess_${DateTime.now().millisecondsSinceEpoch}';
    _setupHalf();
  }

  void _restartMatch({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(nextVsBot: nextVsBot ?? _vsBot);
    });
  }

  void _setupHalf() {
    _botTimer?.cancel();
    _history.clear();
    _pickerValue = 50;
    _guessSlider = 50;
    _minBound = 1;
    _maxBound = 100;

    if (_half == 0 && _vsBot) {
      // Bot sets secret 1..100 immediately, P1 guesses
      _secret = 1 + _rng.nextInt(100);
      _phase = _NumPhase.guess;
    } else {
      _phase = _NumPhase.curtainPick;
    }
  }

  int get _setterIndex => _half == 0 ? 1 : 0;
  int get _guesserIndex => _half == 0 ? 0 : 1;

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _confirmSecret() {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      _secret = _pickerValue;
      _guessSlider = 50;
      _minBound = 1;
      _maxBound = 100;
      _history.clear();
      if (_vsBot && _guesserIndex == 1) {
        _phase = _NumPhase.botGuessing;
        _startBotGuessLoop();
      } else {
        _phase = _NumPhase.guess;
      }
    });
  }

  void _startBotGuessLoop() {
    _botTimer?.cancel();
    _botTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
      if (!mounted || _phase != _NumPhase.botGuessing) {
        t.cancel();
        return;
      }
      final int guess = _pickBotGuess();
      _submitGuessValue(guess, fromBot: true);
    });
  }

  int _pickBotGuess() {
    final mid = (_minBound + _maxBound) ~/ 2;
    switch (_difficulty) {
      case BotDifficulty.easy:
        return _minBound + _rng.nextInt(math.max(1, _maxBound - _minBound + 1));
      case BotDifficulty.hard:
        final offset = _rng.nextInt(9) - 4;
        return (mid + offset).clamp(_minBound, _maxBound);
      case BotDifficulty.superHard:
        return mid;
    }
  }

  void _submitGuessValue(int value, {bool fromBot = false}) {
    if (_phase != _NumPhase.guess && _phase != _NumPhase.botGuessing) return;
    if (_vsBot && _guesserIndex == 1 && !fromBot) return;

    final g = value.clamp(1, 100);
    final diff = (g - _secret).abs();
    _moveCount++;
    _guessesTaken[_guesserIndex]++;

    final String hint = g == _secret
        ? 'EXACT!'
        : g < _secret
            ? 'TOO LOW ↑'
            : 'TOO HIGH ↓';

    final (String temp, Color color) = switch (diff) {
      0 => ('CRACKED!', ArcadeColors.emerald),
      <= 3 => ('BOILING', ArcadeColors.coral),
      <= 9 => ('HOT', const Color(0xFFFF7B00)),
      <= 19 => ('WARM', ArcadeColors.amber),
      <= 35 => ('CHILLY', ArcadeColors.cyan),
      _ => ('FREEZING', const Color(0xFF4CC9F0)),
    };

    if (g < _secret && g + 1 > _minBound) _minBound = g + 1;
    if (g > _secret && g - 1 < _maxBound) _maxBound = g - 1;

    setState(() {
      _history.insert(0, _GuessEntry(g, hint, temp, color));
      _scores[_guesserIndex] = (20 - _guessesTaken[_guesserIndex]).clamp(1, 20);
    });

    if (g == _secret) {
      _botTimer?.cancel();
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);

      Timer(const Duration(milliseconds: 900), () async {
        if (!mounted) return;
        if (_half == 0) {
          setState(() {
            _half = 1;
            _setupHalf();
          });
        } else {
          final winner = PartyHelpers.computeTopScorer(_scores);
          setState(() {
            _phase = _NumPhase.finished;
            _showVictoryOverlay = true;
          });
          final isHigh = await PartyHelpers.finishAndRecord(
            cache: widget.cache,
            gameId: GameId.numberGuess,
            sessionId: _sessionId,
            playerCount: 2,
            vsBot: _vsBot,
            difficulty: _difficulty,
            moveCount: _moveCount,
            scores: _scores,
            winnerIndex: winner,
            durationSeconds: _elapsedSeconds,
          );
          if (mounted) setState(() => _isNewHighScore = isHigh);
        }
      });
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.numberGuess);
    final activeIdx =
        _phase == _NumPhase.curtainPick || _phase == _NumPhase.pickSecret
            ? _setterIndex
            : _guesserIndex;
    final activeColor = ArcadeColors.playerColor(activeIdx);
    final setterName = PartyHelpers.playerName(
      _setterIndex,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final guesserName = PartyHelpers.playerName(
      _guesserIndex,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final winner = PartyHelpers.computeTopScorer(_scores);
    final last = _history.isEmpty ? null : _history.first;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      activePlayer: activeIdx,
      playerCount: 2,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _NumPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary:
          'Guesses used — ${PartyHelpers.playerName(0, vsBot: _vsBot, difficulty: _difficulty, playerNames: _playerNames)}: ${_guessesTaken[0]} vs ${PartyHelpers.playerName(1, vsBot: _vsBot, difficulty: _difficulty, playerNames: _playerNames)}: ${_guessesTaken[1]}. Fewer guesses scores more pts!',
      statusBanner: _phase == _NumPhase.finished
          ? null
          : _phase == _NumPhase.curtainPick || _phase == _NumPhase.pickSecret
              ? '$setterName picking secret (1–100)'
              : '$guesserName hunting $setterName\'s number',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: _phase == _NumPhase.curtainPick
            ? PassDeviceCurtain(
                playerName: setterName,
                playerColor: activeColor,
                prompt:
                    'Tap to secretly choose a number from 1 to 100 for $guesserName to hunt!',
                buttonLabel: 'PICK SECRET NUMBER',
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _phase = _NumPhase.pickSecret),
              )
            : _phase == _NumPhase.pickSecret
                ? PartyCardFrame(
                    accentColor: activeColor,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '${setterName.toUpperCase()}: SECRET NUMBER',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.9,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '$_pickerValue',
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 52,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Slider(
                          value: _pickerValue.toDouble(),
                          min: 1,
                          max: 100,
                          divisions: 99,
                          activeColor: activeColor,
                          onChanged: (v) =>
                              setState(() => _pickerValue = v.round()),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <int>[-10, -1, 1, 10].map((d) {
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: ArcadeButton(
                                label: d > 0 ? '+$d' : '$d',
                                color: activeColor,
                                outlined: true,
                                compact: true,
                                onPressed: () => setState(() => _pickerValue =
                                    (_pickerValue + d).clamp(1, 100)),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: ArcadeButton(
                            label: 'LOCK SECRET & HAND OVER',
                            icon: Icons.lock_rounded,
                            color: activeColor,
                            onPressed: _confirmSecret,
                          ),
                        ),
                      ],
                    ),
                  )
                : PartyCardFrame(
                    accentColor: last?.color ?? activeColor,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              'RANGE: $_minBound – $_maxBound',
                              style: const TextStyle(
                                color: ArcadeColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'GUESSES: ${_guessesTaken[_guesserIndex]}',
                              style: TextStyle(
                                color: activeColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(
                            color: (last?.color ?? ArcadeColors.bgElevated)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: (last?.color ?? ArcadeColors.borderSubtle)
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                          child: Column(
                            children: <Widget>[
                              Text(
                                last == null
                                    ? 'MAKE YOUR FIRST GUESS'
                                    : '${last.tempLabel} · ${last.hint}',
                                style: TextStyle(
                                  color: last?.color ?? ArcadeColors.textPrimary,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: last == null
                                      ? 0.0
                                      : (1.0 -
                                              (last.value - _secret).abs() /
                                                  60.0)
                                          .clamp(0.05, 1.0),
                                  minHeight: 8,
                                  backgroundColor: ArcadeColors.bgElevated,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    last?.color ?? activeColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (_phase == _NumPhase.guess) ...<Widget>[
                          Text(
                            '$_guessSlider',
                            style: TextStyle(
                              color: activeColor,
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Slider(
                            value: _guessSlider
                                .clamp(_minBound, _maxBound)
                                .toDouble(),
                            min: _minBound.toDouble(),
                            max: _maxBound.toDouble(),
                            divisions:
                                math.max(1, _maxBound - _minBound),
                            activeColor: activeColor,
                            onChanged: (v) =>
                                setState(() => _guessSlider = v.round()),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <int>[-5, -1, 1, 5].map((d) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: ArcadeButton(
                                  label: d > 0 ? '+$d' : '$d',
                                  color: activeColor,
                                  outlined: true,
                                  compact: true,
                                  onPressed: () => setState(() => _guessSlider =
                                      (_guessSlider + d)
                                          .clamp(_minBound, _maxBound)),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ArcadeButton(
                              label: 'SUBMIT GUESS',
                              icon: Icons.radar_rounded,
                              color: activeColor,
                              onPressed: () => _submitGuessValue(_guessSlider),
                            ),
                          ),
                        ],
                        if (_history.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: _history.take(8).map((e) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: e.color.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: e.color.withValues(alpha: 0.5)),
                                ),
                                child: Text(
                                  '${e.value} (${e.tempLabel})',
                                  style: TextStyle(
                                    color: e.color,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }
}

// =============================================================================
// 9. RPS SHOWDOWN (GameId.rockPaperScissors) — Classic 3 / Lizard-Spock + Markov
// =============================================================================

enum RpsMove {
  rock('Rock', Icons.landscape_rounded, ArcadeColors.coral),
  paper('Paper', Icons.description_rounded, ArcadeColors.cyan),
  scissors('Scissors', Icons.content_cut_rounded, ArcadeColors.amber),
  lizard('Lizard', Icons.pest_control_rounded, ArcadeColors.emerald),
  spock('Spock', Icons.front_hand_rounded, ArcadeColors.violet);

  const RpsMove(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

enum _RpsPhase { p1Pick, curtainP2, p2Pick, reveal, finished }

class RockPaperScissorsScreen extends StatefulWidget {
  const RockPaperScissorsScreen({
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
  State<RockPaperScissorsScreen> createState() =>
      _RockPaperScissorsScreenState();
}

class _RockPaperScissorsScreenState extends State<RockPaperScissorsScreen> {
  static const int _targetWins = 5;
  static const Map<RpsMove, Set<RpsMove>> _beats = <RpsMove, Set<RpsMove>>{
    RpsMove.rock: <RpsMove>{RpsMove.scissors, RpsMove.lizard},
    RpsMove.paper: <RpsMove>{RpsMove.rock, RpsMove.spock},
    RpsMove.scissors: <RpsMove>{RpsMove.paper, RpsMove.lizard},
    RpsMove.lizard: <RpsMove>{RpsMove.paper, RpsMove.spock},
    RpsMove.spock: <RpsMove>{RpsMove.rock, RpsMove.scissors},
  };

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  bool _lizardSpock = false;
  List<int> _scores = <int>[0, 0];
  int _moveCount = 0;
  int _elapsedSeconds = 0;

  RpsMove? _p1Move;
  RpsMove? _p2Move;
  String _roundResultText = '';
  _RpsPhase _phase = _RpsPhase.p1Pick;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  // Markov chain state tracking player 0's history for Hard/Super Hard AI
  final List<RpsMove> _p1History = <RpsMove>[];
  final Map<String, Map<RpsMove, int>> _markov2 =
      <String, Map<RpsMove, int>>{};
  final Map<RpsMove, Map<RpsMove, int>> _markov1 =
      <RpsMove, Map<RpsMove, int>>{};
  final Map<RpsMove, int> _freq = <RpsMove, int>{};

  Timer? _clockTimer;
  Timer? _revealTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _RpsPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.rockPaperScissors);
  }

  void _initMatch({bool? nextVsBot}) {
    _revealTimer?.cancel();
    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.rockPaperScissors,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = <int>[0, 0];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _p1Move = null;
    _p2Move = null;
    _roundResultText = '';
    _phase = _RpsPhase.p1Pick;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _p1History.clear();
    _markov1.clear();
    _markov2.clear();
    _freq.clear();
    _sessionId = 'rps_${DateTime.now().millisecondsSinceEpoch}';
  }

  void _restartMatch({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(nextVsBot: nextVsBot ?? _vsBot);
    });
  }

  List<RpsMove> get _availableMoves => _lizardSpock
      ? RpsMove.values
      : const <RpsMove>[RpsMove.rock, RpsMove.paper, RpsMove.scissors];

  @override
  void dispose() {
    _clockTimer?.cancel();
    _revealTimer?.cancel();
    super.dispose();
  }

  RpsMove _pickBotMove() {
    final choices = _availableMoves;
    if (_difficulty == BotDifficulty.easy || _p1History.isEmpty) {
      return choices[_rng.nextInt(choices.length)];
    }

    RpsMove? predicted;
    // 2nd-order Markov on Super Hard
    if (_difficulty == BotDifficulty.superHard && _p1History.length >= 2) {
      final key =
          '${_p1History[_p1History.length - 2].name}|${_p1History.last.name}';
      final counts = _markov2[key];
      if (counts != null && counts.isNotEmpty) {
        predicted = _topMove(counts, choices);
      }
    }
    // 1st-order Markov fallback
    if (predicted == null) {
      final counts = _markov1[_p1History.last];
      if (counts != null && counts.isNotEmpty) {
        predicted = _topMove(counts, choices);
      }
    }
    // Global frequency fallback
    predicted ??= _topMove(_freq, choices);

    final double exploitProb =
        _difficulty == BotDifficulty.superHard ? 0.86 : 0.66;
    if (predicted != null && _rng.nextDouble() < exploitProb) {
      final counters =
          choices.where((m) => _beats[m]!.contains(predicted)).toList();
      if (counters.isNotEmpty) {
        return counters[_rng.nextInt(counters.length)];
      }
    }
    return choices[_rng.nextInt(choices.length)];
  }

  RpsMove? _topMove(Map<RpsMove, int> counts, List<RpsMove> allowed) {
    RpsMove? best;
    int bestCount = 0;
    for (final m in allowed) {
      final c = counts[m] ?? 0;
      if (c > bestCount) {
        bestCount = c;
        best = m;
      }
    }
    return best;
  }

  void _recordP1History(RpsMove move) {
    if (_p1History.isNotEmpty) {
      final prev = _p1History.last;
      _markov1.putIfAbsent(prev, () => <RpsMove, int>{});
      _markov1[prev]![move] = (_markov1[prev]![move] ?? 0) + 1;
    }
    if (_p1History.length >= 2) {
      final key =
          '${_p1History[_p1History.length - 2].name}|${_p1History.last.name}';
      _markov2.putIfAbsent(key, () => <RpsMove, int>{});
      _markov2[key]![move] = (_markov2[key]![move] ?? 0) + 1;
    }
    _freq[move] = (_freq[move] ?? 0) + 1;
    _p1History.add(move);
  }

  void _pickMove(RpsMove move) {
    if (_phase == _RpsPhase.p1Pick) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      if (_vsBot) {
        final botMove = _pickBotMove();
        _recordP1History(move);
        _p1Move = move;
        _p2Move = botMove;
        _resolveShowdown();
      } else {
        setState(() {
          _p1Move = move;
          _phase = _RpsPhase.curtainP2;
        });
      }
    } else if (_phase == _RpsPhase.p2Pick) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      _p2Move = move;
      _resolveShowdown();
    }
  }

  void _resolveShowdown() {
    final m1 = _p1Move!;
    final m2 = _p2Move!;
    _moveCount++;
    int? roundWinner;
    if (m1 == m2) {
      _roundResultText = 'DRAW! Both threw ${m1.label}';
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    } else if (_beats[m1]!.contains(m2)) {
      _scores[0]++;
      roundWinner = 0;
      _roundResultText = '${m1.label} beats ${m2.label}!';
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      _scores[1]++;
      roundWinner = 1;
      _roundResultText = '${m2.label} beats ${m1.label}!';
      ArcadeAudioService.instance.playSfx(
        _vsBot ? ArcadeSfx.error : ArcadeSfx.score,
      );
    }

    setState(() => _phase = _RpsPhase.reveal);

    _revealTimer?.cancel();
    _revealTimer = Timer(const Duration(milliseconds: 1450), () async {
      if (!mounted) return;
      if (_scores[0] >= _targetWins || _scores[1] >= _targetWins) {
        final winner = _scores[0] >= _targetWins ? 0 : 1;
        setState(() {
          _phase = _RpsPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.rockPaperScissors,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _p1Move = null;
          _p2Move = null;
          _phase = _RpsPhase.p1Pick;
        });
      }
      if (roundWinner != null) {
        ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.rockPaperScissors);
    final p1Name = PartyHelpers.playerName(
      0,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final p2Name = PartyHelpers.playerName(
      1,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final activeIdx = (_phase == _RpsPhase.curtainP2 || _phase == _RpsPhase.p2Pick)
        ? 1
        : 0;
    final activeColor = ArcadeColors.playerColor(activeIdx);
    final winner = _scores[0] >= _targetWins
        ? 0
        : _scores[1] >= _targetWins
            ? 1
            : null;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      activePlayer: activeIdx,
      playerCount: 2,
      scores: _scores,
      scoreUnit: '/$_targetWins',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _RpsPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
        unit: 'wins',
      ),
      extraControl: GestureDetector(
        onTap: () => setState(() => _lizardSpock = !_lizardSpock),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: (_lizardSpock ? ArcadeColors.violet : ArcadeColors.cyan)
                .withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: (_lizardSpock ? ArcadeColors.violet : ArcadeColors.cyan)
                  .withValues(alpha: 0.5),
            ),
          ),
          child: Text(
            _lizardSpock ? '5-Choice: Lizard-Spock' : 'Classic 3-Choice',
            style: TextStyle(
              color: _lizardSpock ? ArcadeColors.violet : ArcadeColors.cyan,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
      statusBanner: _phase == _RpsPhase.finished
          ? null
          : _phase == _RpsPhase.reveal
              ? _roundResultText
              : _vsBot
                  ? 'First to $_targetWins · Markov AI (${_difficulty.label})'
                  : 'First to $_targetWins · ${activeIdx == 0 ? p1Name : p2Name} pick',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: _phase == _RpsPhase.curtainP2
            ? PassDeviceCurtain(
                playerName: p2Name,
                playerColor: ArcadeColors.coral,
                prompt: '$p1Name locked in a secret throw. Tap to lock yours!',
                buttonLabel: 'REVEAL THROW PAD',
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _phase = _RpsPhase.p2Pick),
              )
            : _phase == _RpsPhase.reveal || _phase == _RpsPhase.finished
                ? PartyCardFrame(
                    accentColor: ArcadeColors.amber,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: <Widget>[
                            _RpsRevealCard(
                              name: p1Name,
                              move: _p1Move ?? RpsMove.rock,
                              accent: ArcadeColors.cyan,
                            ),
                            const Text(
                              'VS',
                              style: TextStyle(
                                color: ArcadeColors.amber,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            _RpsRevealCard(
                              name: p2Name,
                              move: _p2Move ?? RpsMove.rock,
                              accent: ArcadeColors.coral,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          _roundResultText,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  )
                : PartyCardFrame(
                    accentColor: activeColor,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '${(activeIdx == 0 ? p1Name : p2Name).toUpperCase()}: CHOOSE YOUR THROW',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: _availableMoves.map((m) {
                            return SizedBox(
                              width: _lizardSpock ? 132 : 144,
                              child: GestureDetector(
                                onTap: () => _pickMove(m),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 16, horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: m.color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: m.color.withValues(alpha: 0.6),
                                        width: 1.5),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(m.icon, size: 34, color: m.color),
                                      const SizedBox(height: 8),
                                      Text(
                                        m.label.toUpperCase(),
                                        style: TextStyle(
                                          color: m.color,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

class _RpsRevealCard extends StatelessWidget {
  const _RpsRevealCard({
    required this.name,
    required this.move,
    required this.accent,
  });

  final String name;
  final RpsMove move;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          name,
          style: TextStyle(
            color: accent,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            color: move.color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: move.color, width: 1.8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(move.icon, size: 38, color: move.color),
              const SizedBox(height: 4),
              Text(
                move.label,
                style: TextStyle(
                  color: move.color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 10. MATH BATTLE (GameId.quickMath) — True 2P Simultaneous Split-Screen
// =============================================================================

class _MathProblem {
  const _MathProblem(this.prompt, this.answer, this.options);
  final String prompt;
  final int answer;
  final List<int> options;
}

class QuickMathScreen extends StatefulWidget {
  const QuickMathScreen({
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
  State<QuickMathScreen> createState() => _QuickMathScreenState();
}

class _QuickMathScreenState extends State<QuickMathScreen> {
  static const int _targetPoints = 8;
  final math.Random _rng = math.Random();

  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  List<int> _scores = <int>[0, 0];
  List<bool> _locked = <bool>[false, false];
  late _MathProblem _problem;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _finished = false;
  int? _winnerIndex;
  String _flashMessage = 'SOLVE FAST!';
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _p1LockTimer;
  Timer? _p2LockTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.quickMath);
  }

  void _initMatch({bool? nextVsBot}) {
    _botTimer?.cancel();
    _p1LockTimer?.cancel();
    _p2LockTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.quickMath,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = <int>[0, 0];
    _locked = <bool>[false, false];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _finished = false;
    _winnerIndex = null;
    _flashMessage = 'SOLVE FAST!';
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'qmath_${DateTime.now().millisecondsSinceEpoch}';
    _nextProblem();
  }

  void _restartMatch({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(nextVsBot: nextVsBot ?? _vsBot);
    });
  }

  void _nextProblem() {
    _botTimer?.cancel();
    final op = _rng.nextInt(3);
    int a;
    int b;
    int ans;
    String sym;
    if (op == 0) {
      a = 6 + _rng.nextInt(38);
      b = 5 + _rng.nextInt(35);
      ans = a + b;
      sym = '+';
    } else if (op == 1) {
      a = 15 + _rng.nextInt(45);
      b = 3 + _rng.nextInt(a - 2);
      ans = a - b;
      sym = '−';
    } else {
      a = 2 + _rng.nextInt(11);
      b = 2 + _rng.nextInt(11);
      ans = a * b;
      sym = '×';
    }

    final opts = <int>{ans};
    while (opts.length < 4) {
      final delta = (_rng.nextInt(9) + 1) * (_rng.nextBool() ? 1 : -1);
      final candidate = ans + delta;
      if (candidate >= 0) opts.add(candidate);
    }
    final list = opts.toList()..shuffle(_rng);

    _problem = _MathProblem('$a $sym $b = ?', ans, list);
    _locked = <bool>[false, false];
    _scheduleBotSolve();
  }

  void _scheduleBotSolve() {
    _botTimer?.cancel();
    if (!_vsBot || _finished) return;
    final int minMs = switch (_difficulty) {
      BotDifficulty.easy => 2400,
      BotDifficulty.hard => 1300,
      BotDifficulty.superHard => 780,
    };
    final int spanMs = switch (_difficulty) {
      BotDifficulty.easy => 1600,
      BotDifficulty.hard => 950,
      BotDifficulty.superHard => 550,
    };
    final double acc = switch (_difficulty) {
      BotDifficulty.easy => 0.72,
      BotDifficulty.hard => 0.90,
      BotDifficulty.superHard => 0.97,
    };

    _botTimer = Timer(Duration(milliseconds: minMs + _rng.nextInt(spanMs)), () {
      if (!mounted || _finished || _locked[1]) return;
      if (_rng.nextDouble() < acc) {
        _handleAnswer(1, _problem.answer, fromBot: true);
      } else {
        final wrong = _problem.options.firstWhere((o) => o != _problem.answer);
        _handleAnswer(1, wrong, fromBot: true);
      }
    });
  }

  Future<void> _handleAnswer(int player, int value,
      {bool fromBot = false}) async {
    if (_finished || _locked[player]) return;
    if (_vsBot && player == 1 && !fromBot) return;

    _moveCount++;
    if (value == _problem.answer) {
      _botTimer?.cancel();
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _scores[player]++;
        _flashMessage =
            '${PartyHelpers.playerName(player, vsBot: _vsBot, difficulty: _difficulty, playerNames: _playerNames)} +1!';
      });

      if (_scores[player] >= _targetPoints) {
        _finished = true;
        _winnerIndex = player;
        setState(() => _showVictoryOverlay = true);
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.quickMath,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: _winnerIndex,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() => _nextProblem());
      }
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _scores[player] = math.max(0, _scores[player] - 1);
        _locked[player] = true;
      });
      final t = Timer(const Duration(milliseconds: 700), () {
        if (!mounted || _finished) return;
        setState(() => _locked[player] = false);
        if (_vsBot && player == 1) _scheduleBotSolve();
      });
      if (player == 0) {
        _p1LockTimer?.cancel();
        _p1LockTimer = t;
      } else {
        _p2LockTimer?.cancel();
        _p2LockTimer = t;
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _p1LockTimer?.cancel();
    _p2LockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.quickMath);
    final p1Name = PartyHelpers.playerName(
      0,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final p2Name = PartyHelpers.playerName(
      1,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      activePlayer: _scores[0] >= _scores[1] ? 0 : 1,
      playerCount: 2,
      scores: _scores,
      scoreUnit: '/$_targetPoints',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _finished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: _winnerIndex,
      ),
      statusBanner: _finished ? null : _flashMessage,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          decoration: BoxDecoration(
            color: ArcadeColors.bgSurface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: ArcadeColors.borderSubtle, width: 1.4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              // TOP HALF: P2 or Bot
              Expanded(
                child: RotatedBox(
                  quarterTurns: _vsBot ? 0 : 2,
                  child: _buildHalfPad(
                    playerIndex: 1,
                    name: p2Name,
                    color: ArcadeColors.coral,
                    interactive: !_vsBot,
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
                color: ArcadeColors.bgDeep,
                child: Text(
                  'FIRST TO $_targetPoints PTS · $_flashMessage',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ArcadeColors.amber,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              // BOTTOM HALF: P1
              Expanded(
                child: _buildHalfPad(
                  playerIndex: 0,
                  name: p1Name,
                  color: ArcadeColors.cyan,
                  interactive: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHalfPad({
    required int playerIndex,
    required String name,
    required Color color,
    required bool interactive,
  }) {
    final locked = _locked[playerIndex];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                name.toUpperCase(),
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                '${_scores[playerIndex]}/$_targetPoints',
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              locked ? 'LOCKED (-1)' : _problem.prompt,
              style: TextStyle(
                color: locked ? ArcadeColors.coral : ArcadeColors.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.8,
              children: _problem.options.map((opt) {
                return GestureDetector(
                  onTap: (!interactive || locked)
                      ? null
                      : () => _handleAnswer(playerIndex, opt),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: locked
                          ? ArcadeColors.bgElevated.withValues(alpha: 0.5)
                          : color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: locked
                            ? ArcadeColors.borderSubtle
                            : color.withValues(alpha: 0.65),
                        width: 1.4,
                      ),
                    ),
                    child: Text(
                      '$opt',
                      style: TextStyle(
                        color: locked
                            ? ArcadeColors.textMuted
                            : ArcadeColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
