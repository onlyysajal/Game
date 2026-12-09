import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

class SnakesLaddersMoveOutcome {
  const SnakesLaddersMoveOutcome({
    required this.playerIndex,
    required this.roll,
    required this.startPos,
    required this.walkEndPos,
    required this.finalPos,
    required this.hitLadder,
    required this.hitSnake,
    required this.overshot,
    required this.bonusTurn,
    required this.wonGame,
  });

  final int playerIndex;
  final int roll;
  final int startPos;
  final int walkEndPos;
  final int finalPos;
  final bool hitLadder;
  final bool hitSnake;
  final bool overshot;
  final bool bonusTurn;
  final bool wonGame;
}

/// 10x10 Snakes & Ladders engine with tactical 1-per-match Power Reroll and 3-tier AI.
class SnakesLaddersEngine {
  SnakesLaddersEngine({
    int playerCount = 2,
    this.vsBot = false,
  }) : playerCount = playerCount.clamp(2, 4) {
    reset();
  }

  static const Map<int, int> ladders = <int, int>{
    4: 25,
    13: 46,
    33: 49,
    42: 63,
    50: 69,
    62: 81,
    74: 92,
  };

  static const Map<int, int> snakes = <int, int>{
    27: 5,
    40: 3,
    43: 18,
    54: 31,
    66: 45,
    76: 58,
    89: 53,
    99: 41,
  };

  int playerCount;
  bool vsBot;
  late List<int> positions; // 1..100 (start at 1)
  late List<int> rerollsLeft; // 1 Power Reroll per player per match
  int currentPlayer = 0;
  int? pendingRoll;
  bool awaitingRerollChoice = false;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  String statusMessage = 'Roll the die to start climbing!';

  final math.Random _rng = math.Random();

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;

    positions = List<int>.filled(playerCount, 1);
    rerollsLeft = List<int>.filled(playerCount, 1);
    currentPlayer = 0;
    pendingRoll = null;
    awaitingRerollChoice = false;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    statusMessage = 'Roll the die to start climbing!';
  }

  static math.Point<double> tileCenterNormalized(int tile) {
    final t = tile.clamp(1, 100);
    final idx = t - 1;
    final rowFromBottom = idx ~/ 10;
    final row = 9 - rowFromBottom;
    final colInRow = idx % 10;
    final col = rowFromBottom.isEven ? colInRow : 9 - colInRow;
    return math.Point<double>((col + 0.5) / 10.0, (row + 0.5) / 10.0);
  }

  int rollDie() {
    if (isFinished) return 1;
    final roll = _rng.nextInt(6) + 1;
    pendingRoll = roll;
    awaitingRerollChoice = rerollsLeft[currentPlayer] > 0;
    statusMessage = _previewMessage(currentPlayer, roll);
    return roll;
  }

  int usePowerReroll() {
    if (isFinished || !awaitingRerollChoice || rerollsLeft[currentPlayer] <= 0) {
      return pendingRoll ?? 1;
    }
    rerollsLeft[currentPlayer]--;
    awaitingRerollChoice = false;
    final roll = _rng.nextInt(6) + 1;
    pendingRoll = roll;
    statusMessage = 'Power Reroll! Rolled $roll!';
    return roll;
  }

  String _previewMessage(int player, int roll) {
    final start = positions[player];
    final target = start + roll;
    if (target > 100) {
      return 'Rolled $roll — overshoots 100 (need ${100 - start})';
    }
    if (ladders.containsKey(target)) {
      return 'Rolled $roll -> Tile $target · LADDER to ${ladders[target]}!';
    }
    if (snakes.containsKey(target)) {
      return 'Rolled $roll -> Tile $target · SNAKE to ${snakes[target]}!';
    }
    return 'Rolled $roll -> Tile $target';
  }

  SnakesLaddersMoveOutcome? commitPendingRoll() {
    if (isFinished || pendingRoll == null) return null;
    final roll = pendingRoll!;
    final p = currentPlayer;
    final startPos = positions[p];
    awaitingRerollChoice = false;
    pendingRoll = null;
    moveCount++;

    final rawEnd = startPos + roll;
    bool overshot = false;
    int walkEnd = rawEnd;
    int finalPos = rawEnd;
    bool hitLadder = false;
    bool hitSnake = false;

    if (rawEnd > 100) {
      overshot = true;
      walkEnd = startPos;
      finalPos = startPos;
    } else {
      if (ladders.containsKey(rawEnd)) {
        finalPos = ladders[rawEnd]!;
        hitLadder = true;
      } else if (snakes.containsKey(rawEnd)) {
        finalPos = snakes[rawEnd]!;
        hitSnake = true;
      }
      positions[p] = finalPos;
    }

    final won = finalPos == 100;
    if (won) {
      isFinished = true;
      winnerIndex = p;
      statusMessage = 'Reached tile 100!';
      return SnakesLaddersMoveOutcome(
        playerIndex: p,
        roll: roll,
        startPos: startPos,
        walkEndPos: walkEnd,
        finalPos: finalPos,
        hitLadder: hitLadder,
        hitSnake: hitSnake,
        overshot: overshot,
        bonusTurn: false,
        wonGame: true,
      );
    }

    final bonusTurn = roll == 6;
    if (hitLadder) {
      statusMessage = 'Climbed ladder $walkEnd -> $finalPos!';
    } else if (hitSnake) {
      statusMessage = 'Slid down snake $walkEnd -> $finalPos!';
    } else if (overshot) {
      statusMessage = 'Need exact roll (${100 - startPos}) to reach 100!';
    } else {
      statusMessage = bonusTurn
          ? 'Moved to $finalPos · Bonus roll for 6!'
          : 'Moved to tile $finalPos.';
    }

    if (!bonusTurn) {
      currentPlayer = (currentPlayer + 1) % playerCount;
    }

    return SnakesLaddersMoveOutcome(
      playerIndex: p,
      roll: roll,
      startPos: startPos,
      walkEndPos: walkEnd,
      finalPos: finalPos,
      hitLadder: hitLadder,
      hitSnake: hitSnake,
      overshot: overshot,
      bonusTurn: bonusTurn,
      wonGame: false,
    );
  }

  /// Decides whether the bot should spend its 1-per-match Power Reroll on [pendingRoll].
  bool shouldBotUsePowerReroll({BotDifficulty difficulty = BotDifficulty.hard}) {
    if (!awaitingRerollChoice ||
        pendingRoll == null ||
        rerollsLeft[currentPlayer] <= 0) {
      return false;
    }
    final roll = pendingRoll!;
    final pos = positions[currentPlayer];
    final target = pos + roll;

    if (difficulty == BotDifficulty.easy) {
      return roll <= 2 && _rng.nextDouble() < 0.2;
    }

    if (difficulty == BotDifficulty.hard) {
      // Avoid big snake drops or missed win
      if (target <= 100 && snakes.containsKey(target)) {
        final drop = target - snakes[target]!;
        if (drop >= 14) return true;
      }
      if (target > 100) return true;
      // If a ladder is 1..2 steps away and current roll misses it when behind
      final maxOther = _maxOpponentPos(currentPlayer);
      if (maxOther > pos + 10 && roll <= 2) {
        for (final entry in ladders.entries) {
          if (entry.key > pos && entry.key <= pos + 6 && entry.key != target) {
            return true;
          }
        }
      }
      return false;
    }

    // Super Hard: Expected Value comparison
    final currentVal = _rollOutcomeValue(pos, roll);
    double ev = 0;
    for (int d = 1; d <= 6; d++) {
      ev += _rollOutcomeValue(pos, d);
    }
    ev /= 6.0;
    return ev > currentVal + 2.5;
  }

  int _maxOpponentPos(int self) {
    int best = 1;
    for (int i = 0; i < playerCount; i++) {
      if (i != self && positions[i] > best) best = positions[i];
    }
    return best;
  }

  double _rollOutcomeValue(int startPos, int roll) {
    final target = startPos + roll;
    if (target > 100) return startPos.toDouble() - 3.0;
    if (target == 100) return 150.0;
    int end = target;
    if (ladders.containsKey(target)) end = ladders[target]!;
    if (snakes.containsKey(target)) end = snakes[target]!;
    return end.toDouble() + (roll == 6 ? 4.0 : 0.0);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerCount': playerCount,
        'vsBot': vsBot,
        'positions': positions,
        'rerollsLeft': rerollsLeft,
        'currentPlayer': currentPlayer,
        'pendingRoll': pendingRoll,
        'awaitingRerollChoice': awaitingRerollChoice,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'statusMessage': statusMessage,
      };

  static SnakesLaddersEngine fromJson(Map<String, dynamic> json) {
    final engine = SnakesLaddersEngine(
      playerCount: ((json['playerCount'] as num?) ?? 2).toInt(),
      vsBot: (json['vsBot'] as bool?) ?? false,
    );
    final rawPos = json['positions'] as List?;
    if (rawPos != null && rawPos.length == engine.playerCount) {
      engine.positions = rawPos.map((e) => (e as num).toInt()).toList();
    }
    final rawRerolls = json['rerollsLeft'] as List?;
    if (rawRerolls != null && rawRerolls.length == engine.playerCount) {
      engine.rerollsLeft = rawRerolls.map((e) => (e as num).toInt()).toList();
    }
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.pendingRoll = (json['pendingRoll'] as num?)?.toInt();
    engine.awaitingRerollChoice =
        (json['awaitingRerollChoice'] as bool?) ?? false;
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    engine.statusMessage =
        (json['statusMessage'] as String?) ?? 'Roll the die!';
    return engine;
  }
}

/// Interactive 10x10 Snakes & Ladders screen wrapping [GameShell].
class SnakesLaddersScreen extends StatefulWidget {
  const SnakesLaddersScreen({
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
  State<SnakesLaddersScreen> createState() => _SnakesLaddersScreenState();
}

class _SnakesLaddersScreenState extends State<SnakesLaddersScreen>
    with TickerProviderStateMixin {
  late SnakesLaddersEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _hopTimer;
  late AnimationController _diceCtrl;
  late AnimationController _slideCtrl;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _isRolling = false;
  bool _isAnimatingMove = false;
  int _displayDie = 1;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  // Visual overrides during animation
  int? _animPlayer;
  math.Point<double>? _animNormPos;

  @override
  void initState() {
    super.initState();
    _diceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.snakesLadders);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = SnakesLaddersEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
      _displayDie = _engine.pendingRoll ?? 1;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.snakesLadders);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      final count = (cfg?.playerCount ?? snap?.playerCount ?? 2).clamp(2, 4);
      final vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _engine = SnakesLaddersEngine(playerCount: count, vsBot: vsBot);
      _sessionId = 'snl_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _displayDie = 1;
    }
    _showVictoryOverlay = _engine.isFinished;
    _isNewHighScore = false;
    _maybeTriggerBot();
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
    _hopTimer?.cancel();
    _diceCtrl.dispose();
    _slideCtrl.dispose();
    super.dispose();
  }

  bool get _isCurrentBot =>
      _engine.vsBot && !_engine.isFinished && _engine.currentPlayer > 0;

  String _playerName(int index) {
    if (_engine.vsBot && index > 0) {
      return _engine.playerCount == 2
          ? 'Bot (${_difficulty.label})'
          : 'Bot $index';
    }
    if (index < _playerNames.length && _playerNames[index].trim().isNotEmpty) {
      return _playerNames[index].trim();
    }
    return 'Player ${index + 1}';
  }

  Future<void> _saveProgressOrResult() async {
    final scores = List<int>.from(_engine.positions);
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.snakesLadders,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: scores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) {
        setState(() => _isNewHighScore = isNew);
      }
      return;
    }

    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.snakesLadders,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: scores,
        isFinished: false,
        winnerIndex: null,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (!_isCurrentBot || _isRolling || _isAnimatingMove) return;

    _botTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || _engine.isFinished || !_isCurrentBot) return;
      if (_engine.pendingRoll == null) {
        _performRoll(fromBot: true);
      } else if (_engine.awaitingRerollChoice) {
        if (_engine.shouldBotUsePowerReroll(difficulty: _difficulty)) {
          _performPowerReroll(fromBot: true);
        } else {
          _commitAndAnimate();
        }
      } else {
        _commitAndAnimate();
      }
    });
  }

  void _performRoll({bool fromBot = false}) {
    if (_engine.isFinished ||
        _isRolling ||
        _isAnimatingMove ||
        _engine.pendingRoll != null) {
      return;
    }
    if (!fromBot && _isCurrentBot) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    _diceCtrl.forward(from: 0);

    setState(() => _isRolling = true);
    int ticks = 0;
    _hopTimer?.cancel();
    _hopTimer = Timer.periodic(const Duration(milliseconds: 55), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      ticks++;
      if (ticks < 5) {
        setState(() {
          _displayDie = (_displayDie + ticks) % 6 + 1;
        });
        return;
      }
      timer.cancel();
      final roll = _engine.rollDie();
      setState(() {
        _isRolling = false;
        _displayDie = roll;
      });

      if (_engine.awaitingRerollChoice) {
        _saveProgressOrResult();
        _maybeTriggerBot();
      } else {
        _commitAndAnimate();
      }
    });
  }

  void _performPowerReroll({bool fromBot = false}) {
    if (_engine.isFinished ||
        _isRolling ||
        _isAnimatingMove ||
        !_engine.awaitingRerollChoice) {
      return;
    }
    if (!fromBot && _isCurrentBot) return;

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    _diceCtrl.forward(from: 0);

    setState(() => _isRolling = true);
    int ticks = 0;
    _hopTimer?.cancel();
    _hopTimer = Timer.periodic(const Duration(milliseconds: 55), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      ticks++;
      if (ticks < 5) {
        setState(() {
          _displayDie = (_displayDie + ticks) % 6 + 1;
        });
        return;
      }
      timer.cancel();
      final roll = _engine.usePowerReroll();
      setState(() {
        _isRolling = false;
        _displayDie = roll;
      });
      _commitAndAnimate();
    });
  }

  void _commitAndAnimate() {
    if (_isAnimatingMove || _isRolling || _engine.pendingRoll == null) return;
    final outcome = _engine.commitPendingRoll();
    if (outcome == null) return;

    if (outcome.overshot) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {});
      _saveProgressOrResult();
      _maybeTriggerBot();
      return;
    }

    setState(() {
      _isAnimatingMove = true;
      _animPlayer = outcome.playerIndex;
      _animNormPos = SnakesLaddersEngine.tileCenterNormalized(outcome.startPos);
    });

    int curTile = outcome.startPos;
    _hopTimer?.cancel();
    _hopTimer = Timer.periodic(const Duration(milliseconds: 115), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (curTile < outcome.walkEndPos) {
        curTile++;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
        setState(() {
          _animNormPos = SnakesLaddersEngine.tileCenterNormalized(curTile);
        });
        return;
      }

      timer.cancel();
      if (outcome.hitLadder || outcome.hitSnake) {
        if (outcome.hitLadder) {
          ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        } else {
          ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        }

        final fromPt =
            SnakesLaddersEngine.tileCenterNormalized(outcome.walkEndPos);
        final toPt = SnakesLaddersEngine.tileCenterNormalized(outcome.finalPos);

        void onSlideTick() {
          if (!mounted) return;
          final t = Curves.easeInOut.transform(_slideCtrl.value);
          setState(() {
            _animNormPos = math.Point<double>(
              fromPt.x + (toPt.x - fromPt.x) * t,
              fromPt.y + (toPt.y - fromPt.y) * t,
            );
          });
        }

        _slideCtrl.addListener(onSlideTick);
        _slideCtrl.forward(from: 0).then((_) {
          _slideCtrl.removeListener(onSlideTick);
          if (!mounted) return;
          _finishAnimation(outcome);
        });
      } else {
        _finishAnimation(outcome);
      }
    });
  }

  Future<void> _finishAnimation(SnakesLaddersMoveOutcome outcome) async {
    setState(() {
      _isAnimatingMove = false;
      _animPlayer = null;
      _animNormPos = null;
      if (outcome.wonGame) {
        _showVictoryOverlay = true;
      }
    });

    if (outcome.wonGame) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    }

    await _saveProgressOrResult();
    _maybeTriggerBot();
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    _hopTimer?.cancel();
    _slideCtrl.stop();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextPlayerCount: nextPlayerCount,
        nextVsBot: nextVsBot,
      );
      _sessionId = 'snl_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _isRolling = false;
      _isAnimatingMove = false;
      _animPlayer = null;
      _animNormPos = null;
      _displayDie = 1;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveProgressOrResult();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.snakesLadders);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final scores = List<int>.from(_engine.positions);
    final winnerName = _engine.winnerIndex != null
        ? _playerName(_engine.winnerIndex!)
        : 'Draw';
    final rerollsRemaining = _engine.rerollsLeft[_engine.currentPlayer];

    final seatControl = Container(
      decoration: BoxDecoration(
        color: ArcadeColors.bgElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <int>[2, 3, 4].map((count) {
          final selected = _engine.playerCount == count;
          return GestureDetector(
            onTap: () {
              if (!selected) {
                ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                _handleRestart(nextPlayerCount: count);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? meta.accentColor.withValues(alpha: 0.24)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${count}P',
                style: TextStyle(
                  color: selected
                      ? meta.accentColor
                      : ArcadeColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: _engine.playerCount,
      scores: scores,
      vsBot: _engine.vsBot,
      extraControl: _engine.vsBot ? seatControl : null,
      onChangePlayerCount: (c) => _handleRestart(nextPlayerCount: c),
      scoreUnit: '/100',
      statusBanner: _engine.isFinished
          ? null
          : (_isCurrentBot
              ? '${_playerName(_engine.currentPlayer)} is taking turn...'
              : _engine.statusMessage),
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '$winnerName conquered Tile 100 in ${_engine.moveCount} rolls!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      board: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest.shortestSide;
                  final cell = size / 10.0;

                  // Group players on same tile so tokens don't hide each other
                  final tileBuckets = <String, List<int>>{};
                  final normCoords = <int, math.Point<double>>{};
                  for (int p = 0; p < _engine.playerCount; p++) {
                    final pt = (_animPlayer == p && _animNormPos != null)
                        ? _animNormPos!
                        : SnakesLaddersEngine.tileCenterNormalized(
                            _engine.positions[p]);
                    normCoords[p] = pt;
                    final key =
                        '${pt.x.toStringAsFixed(2)}_${pt.y.toStringAsFixed(2)}';
                    tileBuckets.putIfAbsent(key, () => <int>[]).add(p);
                  }

                  return Container(
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.55),
                        width: 2,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.16),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        children: <Widget>[
                          CustomPaint(
                            size: Size(size, size),
                            painter: _SnakesLaddersPainter(),
                          ),
                          ...List<Widget>.generate(_engine.playerCount, (p) {
                            final pt = normCoords[p]!;
                            final key =
                                '${pt.x.toStringAsFixed(2)}_${pt.y.toStringAsFixed(2)}';
                            final stack = tileBuckets[key]!;
                            final idx = stack.indexOf(p);
                            double dx = 0;
                            double dy = 0;
                            if (stack.length > 1) {
                              final angle = (idx / stack.length) * math.pi * 2;
                              dx = math.cos(angle) * cell * 0.2;
                              dy = math.sin(angle) * cell * 0.2;
                            }
                            final tokSize = stack.length > 1
                                ? cell * 0.52
                                : cell * 0.64;
                            final color = ArcadeColors.playerColor(p);
                            final isActive = p == _engine.currentPlayer;

                            return AnimatedPositioned(
                              key: ValueKey<String>('snl_p$p'),
                              duration: const Duration(milliseconds: 95),
                              left: pt.x * size - tokSize / 2 + dx,
                              top: pt.y * size - tokSize / 2 + dy,
                              width: tokSize,
                              height: tokSize,
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: <Color>[
                                      Colors.white,
                                      color,
                                      Color.lerp(color, Colors.black, 0.35)!,
                                    ],
                                    stops: const <double>[0.0, 0.48, 1.0],
                                  ),
                                  border: Border.all(
                                    color: isActive
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.6),
                                    width: isActive ? 2.2 : 1.3,
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: color.withValues(
                                          alpha: isActive ? 0.85 : 0.45),
                                      blurRadius: isActive ? 10 : 4,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Text(
                                    'P${p + 1}',
                                    style: TextStyle(
                                      color: ArcadeColors.bgDeep,
                                      fontSize: tokSize * 0.38,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Control Bar with Die + Power Reroll
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: ArcadeColors.bgElevated.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: activeColor.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: <Widget>[
                RotationTransition(
                  turns: Tween<double>(begin: 0, end: 1).animate(
                    CurvedAnimation(
                      parent: _diceCtrl,
                      curve: Curves.easeOutBack,
                    ),
                  ),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: activeColor, width: 2),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.3),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Text(
                      '$_displayDie',
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '${_playerName(_engine.currentPlayer)} · Tile ${_engine.positions[_engine.currentPlayer]}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: activeColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'Power Reroll: $rerollsRemaining left',
                        style: TextStyle(
                          color: rerollsRemaining > 0
                              ? ArcadeColors.amber
                              : ArcadeColors.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (_engine.awaitingRerollChoice &&
                    !_isCurrentBot &&
                    !_isRolling &&
                    !_isAnimatingMove) ...<Widget>[
                  ArcadeButton(
                    label: 'REROLL',
                    icon: Icons.bolt_rounded,
                    compact: true,
                    color: ArcadeColors.amber,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: () => _performPowerReroll(),
                  ),
                  const SizedBox(width: 6),
                  ArcadeButton(
                    label: 'MOVE',
                    compact: true,
                    color: activeColor,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: _commitAndAnimate,
                  ),
                ] else
                  ArcadeButton(
                    label: _isRolling
                        ? '...'
                        : (_isAnimatingMove ? 'MOVING' : 'ROLL'),
                    icon: Icons.casino_rounded,
                    compact: true,
                    color: activeColor,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: (!_isRolling &&
                            !_isAnimatingMove &&
                            !_isCurrentBot &&
                            !_engine.isFinished &&
                            _engine.pendingRoll == null)
                        ? () => _performRoll()
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SnakesLaddersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 10.0;

    // 1. Draw 10x10 serpentine tiles
    for (int tile = 1; tile <= 100; tile++) {
      final centerNorm = SnakesLaddersEngine.tileCenterNormalized(tile);
      final rect = Rect.fromCenter(
        center: Offset(centerNorm.x * size.width, centerNorm.y * size.height),
        width: cell,
        height: cell,
      );

      final isLadderBase = SnakesLaddersEngine.ladders.containsKey(tile);
      final isSnakeHead = SnakesLaddersEngine.snakes.containsKey(tile);
      final isAlt = ((tile - 1) + ((tile - 1) ~/ 10)).isEven;

      Color fill = isAlt ? const Color(0xFF121C31) : const Color(0xFF19253F);
      if (tile == 100) {
        fill = ArcadeColors.amber.withValues(alpha: 0.35);
      } else if (tile == 1) {
        fill = ArcadeColors.cyan.withValues(alpha: 0.25);
      } else if (isLadderBase) {
        fill = ArcadeColors.emerald.withValues(alpha: 0.22);
      } else if (isSnakeHead) {
        fill = ArcadeColors.coral.withValues(alpha: 0.22);
      }

      canvas.drawRect(rect.deflate(0.5), Paint()..color = fill);
      canvas.drawRect(
        rect,
        Paint()
          ..color = ArcadeColors.borderSubtle.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '$tile',
          style: TextStyle(
            color: tile == 100
                ? ArcadeColors.amber
                : (isLadderBase
                    ? ArcadeColors.emerald
                    : (isSnakeHead
                        ? ArcadeColors.coral
                        : ArcadeColors.textSecondary.withValues(alpha: 0.72))),
            fontSize: (cell * 0.27).clamp(7.5, 11.5),
            fontWeight:
                (tile == 100 || tile == 1 || isLadderBase || isSnakeHead)
                    ? FontWeight.w900
                    : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(rect.left + 3, rect.top + 2));
    }

    // 2. Draw glowing rung ladders
    for (final entry in SnakesLaddersEngine.ladders.entries) {
      final p1n = SnakesLaddersEngine.tileCenterNormalized(entry.key);
      final p2n = SnakesLaddersEngine.tileCenterNormalized(entry.value);
      final p1 = Offset(p1n.x * size.width, p1n.y * size.height);
      final p2 = Offset(p2n.x * size.width, p2n.y * size.height);
      _drawLadder(canvas, p1, p2, cell);
    }

    // 3. Draw curved neon snakes
    int idx = 0;
    for (final entry in SnakesLaddersEngine.snakes.entries) {
      final p1n = SnakesLaddersEngine.tileCenterNormalized(entry.key);
      final p2n = SnakesLaddersEngine.tileCenterNormalized(entry.value);
      final head = Offset(p1n.x * size.width, p1n.y * size.height);
      final tail = Offset(p2n.x * size.width, p2n.y * size.height);
      final color = idx.isEven ? ArcadeColors.coral : ArcadeColors.violet;
      _drawSnake(canvas, head, tail, cell, color);
      idx++;
    }
  }

  void _drawLadder(Canvas canvas, Offset p1, Offset p2, double cell) {
    final diff = p2 - p1;
    final len = diff.distance;
    if (len < 1) return;
    final perp = Offset(-diff.dy / len, diff.dx / len) * (cell * 0.16);

    final glowPaint = Paint()
      ..color = ArcadeColors.emerald.withValues(alpha: 0.28)
      ..strokeWidth = cell * 0.16
      ..strokeCap = StrokeCap.round;

    final railPaint = Paint()
      ..color = ArcadeColors.emerald
      ..strokeWidth = (cell * 0.08).clamp(2.0, 4.0)
      ..strokeCap = StrokeCap.round;

    final rungPaint = Paint()
      ..color = ArcadeColors.amber
      ..strokeWidth = (cell * 0.065).clamp(1.6, 3.2)
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(p1 + perp, p2 + perp, glowPaint);
    canvas.drawLine(p1 - perp, p2 - perp, glowPaint);

    final rungs = (len / (cell * 0.45)).floor().clamp(3, 14);
    for (int i = 1; i < rungs; i++) {
      final t = i / rungs;
      final mid = Offset.lerp(p1, p2, t)!;
      canvas.drawLine(mid - perp, mid + perp, rungPaint);
    }

    canvas.drawLine(p1 + perp, p2 + perp, railPaint);
    canvas.drawLine(p1 - perp, p2 - perp, railPaint);
  }

  void _drawSnake(
    Canvas canvas,
    Offset head,
    Offset tail,
    double cell,
    Color color,
  ) {
    final diff = tail - head;
    final len = diff.distance;
    if (len < 1) return;
    final perp = Offset(-diff.dy / len, diff.dx / len);

    final path = Path()..moveTo(head.dx, head.dy);
    const segments = 24;
    final amp = cell * 0.36;
    for (int i = 1; i <= segments; i++) {
      final t = i / segments;
      final base = Offset.lerp(head, tail, t)!;
      final wave = math.sin(t * math.pi * 3.0) * amp * (1.0 - t * 0.35);
      final pt = base + perp * wave;
      path.lineTo(pt.dx, pt.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.24
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = (cell * 0.13).clamp(3.0, 6.0)
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (cell * 0.04).clamp(1.0, 2.0)
        ..strokeCap = StrokeCap.round,
    );

    // Snake Head
    canvas.drawCircle(
      head,
      cell * 0.19,
      Paint()..color = color,
    );
    canvas.drawCircle(
      head + Offset(-cell * 0.06, -cell * 0.05),
      cell * 0.04,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      head + Offset(cell * 0.06, -cell * 0.05),
      cell * 0.04,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _SnakesLaddersPainter oldDelegate) => false;
}
