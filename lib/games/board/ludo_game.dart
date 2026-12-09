import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

/// Represents one Ludo token belonging to [playerIndex].
class LudoToken {
  LudoToken({
    required this.playerIndex,
    required this.tokenIndex,
    this.progress = -1,
  });

  final int playerIndex;
  final int tokenIndex;

  /// -1 = in yard, 0..50 = main loop, 51..55 = home stretch, 56 = finished.
  int progress;

  bool get isInYard => progress == -1;
  bool get isFinished => progress == 56;
  bool get isOnMainTrack => progress >= 0 && progress <= 50;
  bool get isInHomeStretch => progress >= 51 && progress <= 55;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'p': playerIndex,
        'i': tokenIndex,
        'g': progress,
      };

  static LudoToken fromJson(Map<String, dynamic> json) => LudoToken(
        playerIndex: ((json['p'] as num?) ?? 0).toInt(),
        tokenIndex: ((json['i'] as num?) ?? 0).toInt(),
        progress: ((json['g'] as num?) ?? -1).toInt(),
      );
}

class LudoMoveResult {
  const LudoMoveResult({
    required this.movedTokenIndex,
    required this.fromProgress,
    required this.toProgress,
    required this.capturedCount,
    required this.reachedFinish,
    required this.bonusRoll,
    required this.wonGame,
  });

  final int movedTokenIndex;
  final int fromProgress;
  final int toProgress;
  final int capturedCount;
  final bool reachedFinish;
  final bool bonusRoll;
  final bool wonGame;
}

/// Complete 2-4 player Ludo rules & 3-tier Bot AI engine.
class LudoEngine {
  LudoEngine({
    int playerCount = 4,
    this.vsBot = false,
  }) : playerCount = playerCount.clamp(2, 4) {
    reset();
  }

  /// 52 clockwise main loop cells on a 15x15 grid (row, col).
  static const List<math.Point<int>> mainLoop = <math.Point<int>>[
    // Left arm top row (going right): 0..5
    math.Point<int>(6, 0),
    math.Point<int>(6, 1),
    math.Point<int>(6, 2),
    math.Point<int>(6, 3),
    math.Point<int>(6, 4),
    math.Point<int>(6, 5),
    // Top arm left col (going up): 6..11
    math.Point<int>(5, 6),
    math.Point<int>(4, 6),
    math.Point<int>(3, 6),
    math.Point<int>(2, 6),
    math.Point<int>(1, 6),
    math.Point<int>(0, 6),
    // Top center: 12
    math.Point<int>(0, 7),
    // Top arm right col (going down): 13..18
    math.Point<int>(0, 8),
    math.Point<int>(1, 8),
    math.Point<int>(2, 8),
    math.Point<int>(3, 8),
    math.Point<int>(4, 8),
    math.Point<int>(5, 8),
    // Right arm top row (going right): 19..24
    math.Point<int>(6, 9),
    math.Point<int>(6, 10),
    math.Point<int>(6, 11),
    math.Point<int>(6, 12),
    math.Point<int>(6, 13),
    math.Point<int>(6, 14),
    // Right center: 25
    math.Point<int>(7, 14),
    // Right arm bottom row (going left): 26..31
    math.Point<int>(8, 14),
    math.Point<int>(8, 13),
    math.Point<int>(8, 12),
    math.Point<int>(8, 11),
    math.Point<int>(8, 10),
    math.Point<int>(8, 9),
    // Bottom arm right col (going down): 32..37
    math.Point<int>(9, 8),
    math.Point<int>(10, 8),
    math.Point<int>(11, 8),
    math.Point<int>(12, 8),
    math.Point<int>(13, 8),
    math.Point<int>(14, 8),
    // Bottom center: 38
    math.Point<int>(14, 7),
    // Bottom arm left col (going up): 39..44
    math.Point<int>(14, 6),
    math.Point<int>(13, 6),
    math.Point<int>(12, 6),
    math.Point<int>(11, 6),
    math.Point<int>(10, 6),
    math.Point<int>(9, 6),
    // Left arm bottom row (going left): 45..50
    math.Point<int>(8, 5),
    math.Point<int>(8, 4),
    math.Point<int>(8, 3),
    math.Point<int>(8, 2),
    math.Point<int>(8, 1),
    math.Point<int>(8, 0),
    // Left center: 51
    math.Point<int>(7, 0),
  ];

  /// Corner indices: 0 = Bottom-Left, 1 = Top-Left, 2 = Top-Right, 3 = Bottom-Right.
  static const List<int> cornerStartTrackIndex = <int>[40, 1, 14, 27];

  /// Safe cells on the 52-cell track (4 colored starts + 4 star tiles).
  static const Set<int> safeTrackIndices = <int>{1, 9, 14, 22, 27, 35, 40, 48};

  static const List<List<math.Point<int>>> cornerHomeStretch =
      <List<math.Point<int>>>[
    // Corner 0 (Bottom-Left -> bottom col 7 going up)
    <math.Point<int>>[
      math.Point<int>(13, 7),
      math.Point<int>(12, 7),
      math.Point<int>(11, 7),
      math.Point<int>(10, 7),
      math.Point<int>(9, 7),
    ],
    // Corner 1 (Top-Left -> left row 7 going right)
    <math.Point<int>>[
      math.Point<int>(7, 1),
      math.Point<int>(7, 2),
      math.Point<int>(7, 3),
      math.Point<int>(7, 4),
      math.Point<int>(7, 5),
    ],
    // Corner 2 (Top-Right -> top col 7 going down)
    <math.Point<int>>[
      math.Point<int>(1, 7),
      math.Point<int>(2, 7),
      math.Point<int>(3, 7),
      math.Point<int>(4, 7),
      math.Point<int>(5, 7),
    ],
    // Corner 3 (Bottom-Right -> right row 7 going left)
    <math.Point<int>>[
      math.Point<int>(7, 13),
      math.Point<int>(7, 12),
      math.Point<int>(7, 11),
      math.Point<int>(7, 10),
      math.Point<int>(7, 9),
    ],
  ];

  static const List<List<math.Point<double>>> cornerYardSlots =
      <List<math.Point<double>>>[
    // Corner 0 (BL: rows 9..14, cols 0..5)
    <math.Point<double>>[
      math.Point<double>(10.6, 1.6),
      math.Point<double>(10.6, 3.4),
      math.Point<double>(12.4, 1.6),
      math.Point<double>(12.4, 3.4),
    ],
    // Corner 1 (TL: rows 0..5, cols 0..5)
    <math.Point<double>>[
      math.Point<double>(1.6, 1.6),
      math.Point<double>(1.6, 3.4),
      math.Point<double>(3.4, 1.6),
      math.Point<double>(3.4, 3.4),
    ],
    // Corner 2 (TR: rows 0..5, cols 9..14)
    <math.Point<double>>[
      math.Point<double>(1.6, 10.6),
      math.Point<double>(1.6, 12.4),
      math.Point<double>(3.4, 10.6),
      math.Point<double>(3.4, 12.4),
    ],
    // Corner 3 (BR: rows 9..14, cols 9..14)
    <math.Point<double>>[
      math.Point<double>(10.6, 10.6),
      math.Point<double>(10.6, 12.4),
      math.Point<double>(12.4, 10.6),
      math.Point<double>(12.4, 12.4),
    ],
  ];

  static const List<math.Point<double>> cornerFinishCenter =
      <math.Point<double>>[
    math.Point<double>(8.0, 7.0), // BL bottom triangle
    math.Point<double>(7.0, 6.0), // TL left triangle
    math.Point<double>(6.0, 7.0), // TR top triangle
    math.Point<double>(7.0, 8.0), // BR right triangle
  ];

  int playerCount;
  bool vsBot;
  late List<List<LudoToken>> tokens;
  int currentPlayer = 0;
  int? currentRoll;
  int consecutiveSixes = 0;
  int moveCount = 0;
  bool hasRolled = false;
  bool isFinished = false;
  int? winnerIndex;
  String lastEventText = 'Roll the die to begin!';

  final math.Random _rng = math.Random();

  int cornerForPlayer(int playerIndex) {
    if (playerCount == 2) {
      return playerIndex == 0 ? 0 : 2; // Opposite corners
    }
    return playerIndex.clamp(0, 3);
  }

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;

    tokens = List<List<LudoToken>>.generate(
      playerCount,
      (p) => List<LudoToken>.generate(
        4,
        (t) => LudoToken(playerIndex: p, tokenIndex: t),
      ),
    );
    currentPlayer = 0;
    currentRoll = null;
    consecutiveSixes = 0;
    moveCount = 0;
    hasRolled = false;
    isFinished = false;
    winnerIndex = null;
    lastEventText = 'Roll the die to begin!';
  }

  int? globalTrackIndex(int playerIndex, int progress) {
    if (progress < 0 || progress > 50) return null;
    final start = cornerStartTrackIndex[cornerForPlayer(playerIndex)];
    return (start + progress) % 52;
  }

  math.Point<double> boardCoordForToken(int playerIndex, int tokenIndex, int progress) {
    final corner = cornerForPlayer(playerIndex);
    if (progress < 0) {
      return cornerYardSlots[corner][tokenIndex];
    }
    if (progress <= 50) {
      final g = globalTrackIndex(playerIndex, progress)!;
      final pt = mainLoop[g];
      return math.Point<double>(pt.x.toDouble(), pt.y.toDouble());
    }
    if (progress <= 55) {
      final pt = cornerHomeStretch[corner][progress - 51];
      return math.Point<double>(pt.x.toDouble(), pt.y.toDouble());
    }
    return cornerFinishCenter[corner];
  }

  List<int> eligibleTokenIndices() {
    if (!hasRolled || currentRoll == null || isFinished) return const <int>[];
    final roll = currentRoll!;
    final list = <int>[];
    for (final tok in tokens[currentPlayer]) {
      if (tok.isInYard) {
        if (roll == 6) list.add(tok.tokenIndex);
      } else if (tok.progress + roll <= 56) {
        list.add(tok.tokenIndex);
      }
    }
    return list;
  }

  int rollDie() {
    if (isFinished || hasRolled) return currentRoll ?? 1;
    final roll = _rng.nextInt(6) + 1;
    currentRoll = roll;
    hasRolled = true;

    if (roll == 6) {
      consecutiveSixes++;
      if (consecutiveSixes >= 3) {
        // Triple 6 forfeits turn.
        lastEventText = 'Triple 6! Turn forfeited.';
        consecutiveSixes = 0;
        hasRolled = false;
        currentRoll = null;
        currentPlayer = (currentPlayer + 1) % playerCount;
        return roll;
      }
    } else {
      consecutiveSixes = 0;
    }

    final eligible = eligibleTokenIndices();
    if (eligible.isEmpty) {
      lastEventText = 'Rolled $roll — no eligible moves.';
    } else {
      lastEventText = 'Rolled $roll! Tap a glowing token.';
    }
    return roll;
  }

  void skipTurnWhenNoMoves() {
    if (isFinished) return;
    currentRoll = null;
    hasRolled = false;
    consecutiveSixes = 0;
    currentPlayer = (currentPlayer + 1) % playerCount;
  }

  LudoMoveResult? applyTokenMove(int tokenIndex) {
    if (isFinished || !hasRolled || currentRoll == null) return null;
    final eligible = eligibleTokenIndices();
    if (!eligible.contains(tokenIndex)) return null;

    final roll = currentRoll!;
    final token = tokens[currentPlayer][tokenIndex];
    final fromProgress = token.progress;
    final toProgress = token.isInYard ? 0 : fromProgress + roll;
    token.progress = toProgress;
    moveCount++;

    int capturedCount = 0;
    if (toProgress >= 0 && toProgress <= 50) {
      final destGlobal = globalTrackIndex(currentPlayer, toProgress)!;
      if (!safeTrackIndices.contains(destGlobal)) {
        for (int p = 0; p < playerCount; p++) {
          if (p == currentPlayer) continue;
          for (final other in tokens[p]) {
            if (other.isOnMainTrack &&
                globalTrackIndex(p, other.progress) == destGlobal) {
              other.progress = -1;
              capturedCount++;
            }
          }
        }
      }
    }

    final reachedFinish = toProgress == 56;
    final wonGame = tokens[currentPlayer].every((t) => t.isFinished);

    if (wonGame) {
      isFinished = true;
      winnerIndex = currentPlayer;
      hasRolled = false;
      currentRoll = null;
      lastEventText = 'All 4 tokens home!';
      return LudoMoveResult(
        movedTokenIndex: tokenIndex,
        fromProgress: fromProgress,
        toProgress: toProgress,
        capturedCount: capturedCount,
        reachedFinish: reachedFinish,
        bonusRoll: false,
        wonGame: true,
      );
    }

    final bonusRoll = roll == 6 || capturedCount > 0 || reachedFinish;
    if (capturedCount > 0) {
      lastEventText = 'Captured! Bonus roll earned!';
    } else if (reachedFinish) {
      lastEventText = 'Token finished! Bonus roll earned!';
    } else if (roll == 6) {
      lastEventText = 'Rolled 6! Bonus roll!';
    } else {
      lastEventText = 'Moved token ${toProgress - fromProgress} steps.';
    }

    hasRolled = false;
    currentRoll = null;
    if (!bonusRoll) {
      consecutiveSixes = 0;
      currentPlayer = (currentPlayer + 1) % playerCount;
    }

    return LudoMoveResult(
      movedTokenIndex: tokenIndex,
      fromProgress: fromProgress,
      toProgress: toProgress,
      capturedCount: capturedCount,
      reachedFinish: reachedFinish,
      bonusRoll: bonusRoll,
      wonGame: false,
    );
  }

  List<int> scores() {
    return List<int>.generate(playerCount, (p) {
      int total = 0;
      for (final t in tokens[p]) {
        if (t.isFinished) {
          total += 100;
        } else if (t.progress >= 0) {
          total += t.progress;
        }
      }
      return total;
    });
  }

  int finishedCount(int playerIndex) =>
      tokens[playerIndex].where((t) => t.isFinished).length;

  // ==================== 3-TIER BOT AI ====================

  int? chooseBotToken({BotDifficulty difficulty = BotDifficulty.hard}) {
    final eligible = eligibleTokenIndices();
    if (eligible.isEmpty || currentRoll == null) return null;
    if (eligible.length == 1) return eligible.first;

    if (difficulty == BotDifficulty.easy) {
      return eligible[_rng.nextInt(eligible.length)];
    }

    final roll = currentRoll!;
    int bestToken = eligible.first;
    double bestScore = -1e9;

    for (final idx in eligible) {
      final tok = tokens[currentPlayer][idx];
      final fromP = tok.progress;
      final toP = tok.isInYard ? 0 : fromP + roll;

      double score = 0;

      if (toP == 56) score += 200; // Finishing a token
      if (tok.isInYard) score += 110; // Exiting yard
      if (fromP <= 50 && toP >= 51 && toP < 56) score += 95; // Safe home stretch

      if (toP <= 50) {
        final destG = globalTrackIndex(currentPlayer, toP)!;
        final isSafeDest = safeTrackIndices.contains(destG);

        // Check capture opportunity
        if (!isSafeDest) {
          for (int p = 0; p < playerCount; p++) {
            if (p == currentPlayer) continue;
            for (final enemy in tokens[p]) {
              if (enemy.isOnMainTrack &&
                  globalTrackIndex(p, enemy.progress) == destG) {
                score += 180 + enemy.progress * 1.5;
              }
            }
          }
        }

        if (isSafeDest) {
          score += 55;
        }

        if (difficulty == BotDifficulty.superHard) {
          // Evaluate threat at current position vs destination position
          final curThreat = fromP >= 0 && fromP <= 50
              ? _threatScoreAt(currentPlayer, globalTrackIndex(currentPlayer, fromP)!)
              : 0.0;
          final destThreat = isSafeDest ? 0.0 : _threatScoreAt(currentPlayer, destG);
          score += curThreat * 1.4; // Escaping danger is good
          score -= destThreat * 1.6; // Walking into danger is bad
          // Prefer advancing leading tokens safely
          score += toP * 0.9;
        } else {
          score += toP * 0.6;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        bestToken = idx;
      }
    }

    return bestToken;
  }

  double _threatScoreAt(int player, int globalSq) {
    if (safeTrackIndices.contains(globalSq)) return 0.0;
    double threat = 0.0;
    for (int p = 0; p < playerCount; p++) {
      if (p == player) continue;
      for (final enemy in tokens[p]) {
        if (!enemy.isOnMainTrack) continue;
        final enemyG = globalTrackIndex(p, enemy.progress)!;
        final dist = (globalSq - enemyG + 52) % 52;
        if (dist >= 1 && dist <= 6 && enemy.progress + dist <= 50) {
          threat += 40.0;
        }
      }
    }
    return threat;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerCount': playerCount,
        'vsBot': vsBot,
        'currentPlayer': currentPlayer,
        'currentRoll': currentRoll,
        'consecutiveSixes': consecutiveSixes,
        'moveCount': moveCount,
        'hasRolled': hasRolled,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastEventText': lastEventText,
        'tokens': tokens
            .map((list) => list.map((t) => t.toJson()).toList())
            .toList(),
      };

  static LudoEngine fromJson(Map<String, dynamic> json) {
    final engine = LudoEngine(
      playerCount: ((json['playerCount'] as num?) ?? 4).toInt(),
      vsBot: (json['vsBot'] as bool?) ?? false,
    );
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.currentRoll = (json['currentRoll'] as num?)?.toInt();
    engine.consecutiveSixes = ((json['consecutiveSixes'] as num?) ?? 0).toInt();
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    engine.hasRolled = (json['hasRolled'] as bool?) ?? false;
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    engine.lastEventText =
        (json['lastEventText'] as String?) ?? 'Roll the die!';

    final rawTokens = json['tokens'] as List?;
    if (rawTokens != null && rawTokens.length == engine.playerCount) {
      for (int p = 0; p < engine.playerCount; p++) {
        final list = rawTokens[p] as List?;
        if (list != null && list.length == 4) {
          for (int t = 0; t < 4; t++) {
            final item = list[t];
            if (item is Map<String, dynamic>) {
              engine.tokens[p][t] = LudoToken.fromJson(item);
            }
          }
        }
      }
    }
    return engine;
  }
}

/// Interactive Ludo board screen wrapping [GameShell].
class LudoScreen extends StatefulWidget {
  const LudoScreen({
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
  State<LudoScreen> createState() => _LudoScreenState();
}

class _LudoScreenState extends State<LudoScreen>
    with SingleTickerProviderStateMixin {
  late LudoEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _stepTimer;
  late AnimationController _diceSpinCtrl;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _isAnimating = false;
  bool _isRollingDice = false;
  int _displayDie = 1;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  // Override visual progress for the currently hopping token
  int? _animPlayer;
  int? _animToken;
  int? _animProgress;

  @override
  void initState() {
    super.initState();
    _diceSpinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.ludo);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = LudoEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
      _displayDie = _engine.currentRoll ?? 1;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.ludo);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      final count = (cfg?.playerCount ?? snap?.playerCount ?? 4).clamp(2, 4);
      final vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _engine = LudoEngine(playerCount: count, vsBot: vsBot);
      _sessionId = 'ludo_${DateTime.now().millisecondsSinceEpoch}';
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
    _stepTimer?.cancel();
    _diceSpinCtrl.dispose();
    super.dispose();
  }

  bool get _isCurrentBot =>
      _engine.vsBot && !_engine.isFinished && _engine.currentPlayer > 0;

  Future<void> _saveProgressOrResult() async {
    final scores = _engine.scores();
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.ludo,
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
        gameId: GameId.ludo,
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
    if (!_isCurrentBot || _isAnimating || _isRollingDice) return;

    _botTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted || _engine.isFinished || !_isCurrentBot) return;
      if (!_engine.hasRolled) {
        _performRoll(fromBot: true);
      } else {
        final chosen = _engine.chooseBotToken(difficulty: _difficulty);
        if (chosen != null) {
          _performTokenMove(chosen);
        } else {
          _engine.skipTurnWhenNoMoves();
          setState(() {});
          _saveProgressOrResult();
          _maybeTriggerBot();
        }
      }
    });
  }

  void _performRoll({bool fromBot = false}) {
    if (_engine.isFinished || _engine.hasRolled || _isAnimating || _isRollingDice) {
      return;
    }
    if (!fromBot && _isCurrentBot) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);

    setState(() {
      _isRollingDice = true;
    });
    _diceSpinCtrl.forward(from: 0);

    int ticks = 0;
    _stepTimer?.cancel();
    _stepTimer = Timer.periodic(const Duration(milliseconds: 60), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      ticks++;
      if (ticks < 5) {
        setState(() {
          _displayDie = (ticks * 2 + _displayDie) % 6 + 1;
        });
        return;
      }
      timer.cancel();
      final playerWhoRolled = _engine.currentPlayer;
      final roll = _engine.rollDie();
      setState(() {
        _isRollingDice = false;
        _displayDie = roll;
      });

      if (_engine.currentPlayer != playerWhoRolled) {
        // Triple 6 forfeited
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        _saveProgressOrResult();
        _maybeTriggerBot();
        return;
      }

      final eligible = _engine.eligibleTokenIndices();
      if (eligible.isEmpty) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
        _botTimer = Timer(const Duration(milliseconds: 650), () {
          if (!mounted) return;
          _engine.skipTurnWhenNoMoves();
          setState(() {});
          _saveProgressOrResult();
          _maybeTriggerBot();
        });
      } else {
        _maybeTriggerBot();
      }
    });
  }

  void _performTokenMove(int tokenIndex) {
    if (_isAnimating || _isRollingDice || _engine.isFinished) return;
    if (!_engine.eligibleTokenIndices().contains(tokenIndex)) return;

    final movingPlayer = _engine.currentPlayer;
    final fromP = _engine.tokens[movingPlayer][tokenIndex].progress;
    final roll = _engine.currentRoll!;
    final toP = fromP < 0 ? 0 : fromP + roll;

    if (fromP < 0) {
      // Immediate exit from yard
      final res = _engine.applyTokenMove(tokenIndex);
      if (res == null) return;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {
        if (res.wonGame) _showVictoryOverlay = true;
      });
      _afterMoveApplied(res);
      return;
    }

    // Step-by-step hop animation along the track
    setState(() {
      _isAnimating = true;
      _animPlayer = movingPlayer;
      _animToken = tokenIndex;
      _animProgress = fromP;
    });

    int cur = fromP;
    _stepTimer?.cancel();
    _stepTimer = Timer.periodic(const Duration(milliseconds: 95), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      cur++;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      setState(() {
        _animProgress = cur;
      });

      if (cur >= toP) {
        timer.cancel();
        final res = _engine.applyTokenMove(tokenIndex);
        setState(() {
          _isAnimating = false;
          _animPlayer = null;
          _animToken = null;
          _animProgress = null;
          if (res != null && res.wonGame) {
            _showVictoryOverlay = true;
          }
        });
        if (res != null) {
          _afterMoveApplied(res);
        }
      }
    });
  }

  Future<void> _afterMoveApplied(LudoMoveResult res) async {
    if (res.wonGame) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    } else if (res.capturedCount > 0 || res.reachedFinish) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    }

    await _saveProgressOrResult();
    _maybeTriggerBot();
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    _stepTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextPlayerCount: nextPlayerCount,
        nextVsBot: nextVsBot,
      );
      _sessionId = 'ludo_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _isAnimating = false;
      _isRollingDice = false;
      _animPlayer = null;
      _animToken = null;
      _animProgress = null;
      _displayDie = 1;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveProgressOrResult();
    _maybeTriggerBot();
  }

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

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.ludo);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final eligibleTokens = (!_isAnimating && !_isRollingDice && !_isCurrentBot)
        ? _engine.eligibleTokenIndices().toSet()
        : const <int>{};

    final scores = _engine.scores();
    final winnerName = _engine.winnerIndex != null
        ? _playerName(_engine.winnerIndex!)
        : 'Draw';

    // Build player count switcher for both Pass & Play and vs Bot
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
      scoreUnit: ' pts',
      statusBanner: _engine.isFinished
          ? null
          : (_isCurrentBot
              ? '${_playerName(_engine.currentPlayer)} is rolling...'
              : _engine.lastEventText),
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '$winnerName raced all 4 tokens home in ${_engine.moveCount} moves!',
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
                  final boardSize = constraints.biggest.shortestSide;
                  final cellSize = boardSize / 15.0;

                  // Group tokens by visual coordinate to compute overlap micro-offsets
                  final coordBuckets = <String, List<LudoToken>>{};
                  for (int p = 0; p < _engine.playerCount; p++) {
                    for (int t = 0; t < 4; t++) {
                      final tok = _engine.tokens[p][t];
                      final effProgress =
                          (_animPlayer == p && _animToken == t)
                              ? _animProgress!
                              : tok.progress;
                      final pt = _engine.boardCoordForToken(p, t, effProgress);
                      final key =
                          '${pt.x.toStringAsFixed(1)}_${pt.y.toStringAsFixed(1)}';
                      coordBuckets
                          .putIfAbsent(key, () => <LudoToken>[])
                          .add(tok);
                    }
                  }

                  final tokenWidgets = <Widget>[];
                  for (int p = 0; p < _engine.playerCount; p++) {
                    for (int t = 0; t < 4; t++) {
                      final tok = _engine.tokens[p][t];
                      final effProgress =
                          (_animPlayer == p && _animToken == t)
                              ? _animProgress!
                              : tok.progress;
                      final pt = _engine.boardCoordForToken(p, t, effProgress);
                      final key =
                          '${pt.x.toStringAsFixed(1)}_${pt.y.toStringAsFixed(1)}';
                      final stack = coordBuckets[key]!;
                      final stackIdx = stack.indexOf(tok);

                      double offsetDx = 0;
                      double offsetDy = 0;
                      if (stack.length > 1) {
                        final angle =
                            (stackIdx / stack.length) * math.pi * 2;
                        final spread = cellSize * 0.22;
                        offsetDx = math.cos(angle) * spread;
                        offsetDy = math.sin(angle) * spread;
                      }

                      final tokenSize =
                          stack.length > 1 ? cellSize * 0.68 : cellSize * 0.82;
                      final left =
                          (pt.y + 0.5) * cellSize - tokenSize / 2 + offsetDx;
                      final top =
                          (pt.x + 0.5) * cellSize - tokenSize / 2 + offsetDy;

                      final isEligible = p == _engine.currentPlayer &&
                          eligibleTokens.contains(t);
                      final color = ArcadeColors.playerColor(p);

                      tokenWidgets.add(
                        AnimatedPositioned(
                          key: ValueKey<String>('tok_${p}_$t'),
                          duration: const Duration(milliseconds: 90),
                          curve: Curves.easeOut,
                          left: left,
                          top: top,
                          width: tokenSize,
                          height: tokenSize,
                          child: GestureDetector(
                            onTap: isEligible ? () => _performTokenMove(t) : null,
                            child: AnimatedScale(
                              scale: isEligible ? 1.18 : 1.0,
                              duration: const Duration(milliseconds: 180),
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: <Color>[
                                      Colors.white.withValues(alpha: 0.9),
                                      color,
                                      Color.lerp(color, Colors.black, 0.35)!,
                                    ],
                                    stops: const <double>[0.0, 0.52, 1.0],
                                  ),
                                  border: Border.all(
                                    color: isEligible
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.55),
                                    width: isEligible ? 2.2 : 1.3,
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: color.withValues(
                                        alpha: isEligible ? 0.85 : 0.4,
                                      ),
                                      blurRadius: isEligible ? 12 : 4,
                                    ),
                                  ],
                                ),
                                child: isEligible
                                    ? Center(
                                        child: Container(
                                          width: tokenSize * 0.34,
                                          height: tokenSize * 0.34,
                                          decoration: const BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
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
                            size: Size(boardSize, boardSize),
                            painter: _LudoBoardPainter(
                              playerCount: _engine.playerCount,
                              cornerForPlayer: _engine.cornerForPlayer,
                            ),
                          ),
                          ...tokenWidgets,
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Tactile Die Control Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: ArcadeColors.bgElevated.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: activeColor.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: <Widget>[
                RotationTransition(
                  turns: Tween<double>(begin: 0, end: 1).animate(
                    CurvedAnimation(
                      parent: _diceSpinCtrl,
                      curve: Curves.easeOutBack,
                    ),
                  ),
                  child: _NeonDieFace(
                    value: _displayDie,
                    color: activeColor,
                    size: 46,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '${_playerName(_engine.currentPlayer)}\'s Turn',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: activeColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _engine.hasRolled
                            ? (eligibleTokens.isEmpty
                                ? 'No valid moves...'
                                : 'Tap a glowing token to move $_displayDie')
                            : 'Tap ROLL to cast the die',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ArcadeButton(
                  label: _isRollingDice
                      ? '...'
                      : (_engine.hasRolled ? 'MOVE' : 'ROLL'),
                  icon: Icons.casino_rounded,
                  compact: true,
                  color: activeColor,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: (!_engine.hasRolled &&
                          !_isRollingDice &&
                          !_isAnimating &&
                          !_isCurrentBot &&
                          !_engine.isFinished)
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

class _LudoBoardPainter extends CustomPainter {
  _LudoBoardPainter({
    required this.playerCount,
    required this.cornerForPlayer,
  });

  final int playerCount;
  final int Function(int) cornerForPlayer;

  Color? _colorForCorner(int corner) {
    for (int p = 0; p < playerCount; p++) {
      if (cornerForPlayer(p) == corner) {
        return ArcadeColors.playerColor(p);
      }
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 15.0;

    // Background
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0E1525),
    );

    // Draw 52-cell track tiles
    for (int i = 0; i < LudoEngine.mainLoop.length; i++) {
      final pt = LudoEngine.mainLoop[i];
      final rect = Rect.fromLTWH(pt.y * cell, pt.x * cell, cell, cell);
      Color fill = const Color(0xFF1A253D);

      // Colored start tiles
      for (int c = 0; c < 4; c++) {
        if (LudoEngine.cornerStartTrackIndex[c] == i) {
          final seatColor = _colorForCorner(c);
          if (seatColor != null) {
            fill = seatColor.withValues(alpha: 0.42);
          }
        }
      }

      final isSafe = LudoEngine.safeTrackIndices.contains(i);
      canvas.drawRect(rect.deflate(0.6), Paint()..color = fill);
      canvas.drawRect(
        rect,
        Paint()
          ..color = ArcadeColors.borderSubtle
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );

      if (isSafe) {
        _drawStar(
          canvas,
          rect.center,
          cell * 0.28,
          Colors.white.withValues(alpha: 0.68),
        );
      }
    }

    // Draw 4 Home Stretches
    for (int c = 0; c < 4; c++) {
      final seatColor = _colorForCorner(c) ?? ArcadeColors.textMuted;
      for (final pt in LudoEngine.cornerHomeStretch[c]) {
        final rect = Rect.fromLTWH(pt.y * cell, pt.x * cell, cell, cell);
        canvas.drawRect(
          rect.deflate(0.6),
          Paint()..color = seatColor.withValues(alpha: 0.34),
        );
        canvas.drawRect(
          rect,
          Paint()
            ..color = seatColor.withValues(alpha: 0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8,
        );
      }
    }

    // Draw 4 Corner Yards (6x6 each)
    final yardOrigins = <math.Point<int>>[
      const math.Point<int>(9, 0), // 0: BL
      const math.Point<int>(0, 0), // 1: TL
      const math.Point<int>(0, 9), // 2: TR
      const math.Point<int>(9, 9), // 3: BR
    ];

    for (int c = 0; c < 4; c++) {
      final origin = yardOrigins[c];
      final yardRect = Rect.fromLTWH(
        origin.y * cell,
        origin.x * cell,
        cell * 6,
        cell * 6,
      );
      final seatColor = _colorForCorner(c);
      final baseColor = seatColor ?? ArcadeColors.textMuted;

      canvas.drawRect(
        yardRect,
        Paint()..color = baseColor.withValues(alpha: seatColor != null ? 0.24 : 0.08),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(yardRect.deflate(cell * 0.55), Radius.circular(cell * 0.6)),
        Paint()..color = const Color(0xFF101829),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(yardRect.deflate(cell * 0.55), Radius.circular(cell * 0.6)),
        Paint()
          ..color = baseColor.withValues(alpha: seatColor != null ? 0.75 : 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );

      // 4 yard dock circles
      for (final slot in LudoEngine.cornerYardSlots[c]) {
        final center = Offset((slot.y + 0.5) * cell, (slot.x + 0.5) * cell);
        canvas.drawCircle(
          center,
          cell * 0.52,
          Paint()..color = baseColor.withValues(alpha: seatColor != null ? 0.22 : 0.08),
        );
        canvas.drawCircle(
          center,
          cell * 0.52,
          Paint()
            ..color = baseColor.withValues(alpha: seatColor != null ? 0.65 : 0.2)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }

    // Center 3x3 Finish Home Triangles
    final centerRect = Rect.fromLTWH(6 * cell, 6 * cell, 3 * cell, 3 * cell);
    final mid = centerRect.center;
    final corners = <List<Offset>>[
      // 0: Bottom triangle (BL)
      <Offset>[centerRect.bottomLeft, centerRect.bottomRight, mid],
      // 1: Left triangle (TL)
      <Offset>[centerRect.topLeft, centerRect.bottomLeft, mid],
      // 2: Top triangle (TR)
      <Offset>[centerRect.topLeft, centerRect.topRight, mid],
      // 3: Right triangle (BR)
      <Offset>[centerRect.topRight, centerRect.bottomRight, mid],
    ];
    for (int c = 0; c < 4; c++) {
      final seatColor = _colorForCorner(c) ?? ArcadeColors.textMuted;
      final tri = Path()
        ..moveTo(corners[c][0].dx, corners[c][0].dy)
        ..lineTo(corners[c][1].dx, corners[c][1].dy)
        ..lineTo(corners[c][2].dx, corners[c][2].dy)
        ..close();
      canvas.drawPath(tri, Paint()..color = seatColor.withValues(alpha: 0.45));
      canvas.drawPath(
        tri,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    for (int i = 0; i < 10; i++) {
      final r = i.isEven ? radius : radius * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(center.dx + math.cos(angle) * r,
          center.dy + math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _LudoBoardPainter oldDelegate) =>
      oldDelegate.playerCount != playerCount;
}

class _NeonDieFace extends StatelessWidget {
  const _NeonDieFace({
    required this.value,
    required this.color,
    this.size = 46,
  });

  final int value;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            blurRadius: 12,
          ),
        ],
      ),
      child: CustomPaint(
        painter: _DiePipsPainter(value: value, color: color),
      ),
    );
  }
}

class _DiePipsPainter extends CustomPainter {
  _DiePipsPainter({required this.value, required this.color});

  final int value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final r = size.width * 0.095;
    final l = size.width * 0.27;
    final c = size.width * 0.5;
    final hi = size.width * 0.73;

    final pts = <Offset>[];
    switch (value) {
      case 1:
        pts.add(Offset(c, c));
        break;
      case 2:
        pts.addAll(<Offset>[Offset(l, l), Offset(hi, hi)]);
        break;
      case 3:
        pts.addAll(<Offset>[Offset(l, l), Offset(c, c), Offset(hi, hi)]);
        break;
      case 4:
        pts.addAll(<Offset>[
          Offset(l, l),
          Offset(hi, l),
          Offset(l, hi),
          Offset(hi, hi),
        ]);
        break;
      case 5:
        pts.addAll(<Offset>[
          Offset(l, l),
          Offset(hi, l),
          Offset(c, c),
          Offset(l, hi),
          Offset(hi, hi),
        ]);
        break;
      case 6:
        pts.addAll(<Offset>[
          Offset(l, l),
          Offset(hi, l),
          Offset(l, c),
          Offset(hi, c),
          Offset(l, hi),
          Offset(hi, hi),
        ]);
        break;
    }

    for (final pt in pts) {
      canvas.drawCircle(pt, r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _DiePipsPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}
