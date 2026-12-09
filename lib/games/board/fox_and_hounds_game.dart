import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

class FoxHoundMove {
  const FoxHoundMove({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
  });

  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
}

/// Pure Dart engine & Minimax AI for Fox & Hounds (8×8 asymmetric chase).
class FoxAndHoundsEngine {
  FoxAndHoundsEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 8;

  bool vsBot;
  late math.Point<int> fox;
  late List<math.Point<int>> hounds;
  int currentPlayer = 0; // 0 = Fox, 1 = Hounds
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  math.Point<int>? lastTarget;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    fox = const math.Point<int>(7, 4);
    hounds = <math.Point<int>>[
      const math.Point<int>(0, 1),
      const math.Point<int>(0, 3),
      const math.Point<int>(0, 5),
      const math.Point<int>(0, 7),
    ];
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastTarget = null;
    _undoStack.clear();
  }

  bool _isEmpty(
    int r,
    int c,
    math.Point<int> f,
    List<math.Point<int>> hs,
  ) {
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    if ((r + c).isEven) return false;
    if (f.x == r && f.y == c) return false;
    for (final h in hs) {
      if (h.x == r && h.y == c) return false;
    }
    return true;
  }

  List<FoxHoundMove> legalMovesFor(
    int player, [
    math.Point<int>? f,
    List<math.Point<int>>? hs,
  ]) {
    final fx = f ?? fox;
    final hList = hs ?? hounds;
    final moves = <FoxHoundMove>[];
    if (player == 0) {
      const dirs = <List<int>>[
        <int>[-1, -1],
        <int>[-1, 1],
        <int>[1, -1],
        <int>[1, 1],
      ];
      for (final d in dirs) {
        final nr = fx.x + d[0];
        final nc = fx.y + d[1];
        if (_isEmpty(nr, nc, fx, hList)) {
          moves.add(
            FoxHoundMove(fromRow: fx.x, fromCol: fx.y, toRow: nr, toCol: nc),
          );
        }
      }
    } else {
      for (final h in hList) {
        for (final dc in const <int>[-1, 1]) {
          final nr = h.x + 1;
          final nc = h.y + dc;
          if (_isEmpty(nr, nc, fx, hList)) {
            moves.add(
              FoxHoundMove(fromRow: h.x, fromCol: h.y, toRow: nr, toCol: nc),
            );
          }
        }
      }
    }
    return moves;
  }

  List<FoxHoundMove> legalMovesFromSquare(int r, int c) {
    if (isFinished) return const <FoxHoundMove>[];
    return legalMovesFor(currentPlayer)
        .where((m) => m.fromRow == r && m.fromCol == c)
        .toList();
  }

  List<int> scores() {
    final foxProg = 7 - fox.x;
    final foxMob = legalMovesFor(0).length;
    final houndTrap = 4 - foxMob;
    return <int>[foxProg, houndTrap];
  }

  void _pushUndo() {
    _undoStack.add(toJson());
    if (_undoStack.length > 60) _undoStack.removeAt(0);
  }

  bool undo({bool toHumanTurn = false}) {
    if (!canUndo) return false;
    Map<String, dynamic> snap = _undoStack.removeLast();
    if (toHumanTurn && vsBot) {
      while (_undoStack.isNotEmpty &&
          ((snap['currentPlayer'] as num?)?.toInt() ?? 0) != 0) {
        snap = _undoStack.removeLast();
      }
    }
    _applySnapshot(snap);
    return true;
  }

  bool applyMove(FoxHoundMove move) {
    if (isFinished) return false;
    final legal = legalMovesFor(currentPlayer);
    final match = legal.any(
      (m) =>
          m.fromRow == move.fromRow &&
          m.fromCol == move.fromCol &&
          m.toRow == move.toRow &&
          m.toCol == move.toCol,
    );
    if (!match) return false;

    _pushUndo();
    if (currentPlayer == 0) {
      fox = math.Point<int>(move.toRow, move.toCol);
      lastTarget = fox;
      moveCount++;
      if (fox.x == 0) {
        isFinished = true;
        winnerIndex = 0;
        return true;
      }
      currentPlayer = 1;
      if (legalMovesFor(1).isEmpty) {
        isFinished = true;
        winnerIndex = 0;
      }
    } else {
      final idx = hounds.indexWhere(
        (h) => h.x == move.fromRow && h.y == move.fromCol,
      );
      hounds[idx] = math.Point<int>(move.toRow, move.toCol);
      lastTarget = hounds[idx];
      moveCount++;
      currentPlayer = 0;
      if (legalMovesFor(0).isEmpty) {
        isFinished = true;
        winnerIndex = 1;
      }
    }
    return true;
  }

  FoxHoundMove? chooseBotMove(BotDifficulty difficulty) {
    final moves = legalMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      return moves[rng.nextInt(moves.length)];
    }

    final int depth = difficulty == BotDifficulty.hard ? 3 : 7;
    int bestScore = -999999;
    final bestMoves = <FoxHoundMove>[];
    int alpha = -999999;
    const int beta = 999999;

    for (final m in moves) {
      final nextState = _simulate(fox, hounds, currentPlayer, m);
      final score = -_alphaBeta(
        nextState.fox,
        nextState.hounds,
        1 - currentPlayer,
        depth - 1,
        -beta,
        -alpha,
      );
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(m);
      } else if (score == bestScore) {
        bestMoves.add(m);
      }
      if (bestScore > alpha) alpha = bestScore;
    }
    return bestMoves[rng.nextInt(bestMoves.length)];
  }

  ({math.Point<int> fox, List<math.Point<int>> hounds}) _simulate(
    math.Point<int> f,
    List<math.Point<int>> hs,
    int player,
    FoxHoundMove m,
  ) {
    if (player == 0) {
      return (fox: math.Point<int>(m.toRow, m.toCol), hounds: hs);
    }
    final nextHs = List<math.Point<int>>.from(hs);
    for (int i = 0; i < nextHs.length; i++) {
      if (nextHs[i].x == m.fromRow && nextHs[i].y == m.fromCol) {
        nextHs[i] = math.Point<int>(m.toRow, m.toCol);
        break;
      }
    }
    return (fox: f, hounds: nextHs);
  }

  int _alphaBeta(
    math.Point<int> f,
    List<math.Point<int>> hs,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    // Check terminal states.
    if (f.x == 0) {
      return player == 0 ? (10000 + depth * 20) : (-10000 - depth * 20);
    }
    final moves = legalMovesFor(player, f, hs);
    if (moves.isEmpty) {
      return -10000 - depth * 20;
    }
    if (depth <= 0) {
      return _evaluate(f, hs, player);
    }

    int best = -999999;
    for (final m in moves) {
      final next = _simulate(f, hs, player, m);
      final val = -_alphaBeta(
        next.fox,
        next.hounds,
        1 - player,
        depth - 1,
        -beta,
        -alpha,
      );
      if (val > best) best = val;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _bfsFoxDistance(math.Point<int> f, List<math.Point<int>> hs) {
    final blocked = List<bool>.filled(64, false);
    for (final h in hs) {
      blocked[h.x * 8 + h.y] = true;
    }
    final dist = List<int>.filled(64, -1);
    final q = Queue<int>();
    final start = f.x * 8 + f.y;
    dist[start] = 0;
    q.add(start);

    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      final r = cur ~/ 8;
      final c = cur % 8;
      if (r == 0) return dist[cur];
      for (final dr in const <int>[-1, 1]) {
        for (final dc in const <int>[-1, 1]) {
          final nr = r + dr;
          final nc = c + dc;
          if (nr < 0 || nr >= 8 || nc < 0 || nc >= 8) continue;
          final idx = nr * 8 + nc;
          if (!blocked[idx] && dist[idx] == -1) {
            dist[idx] = dist[cur] + 1;
            q.add(idx);
          }
        }
      }
    }
    return 30; // Unreachable -> trapped behind wall!
  }

  int _evaluate(math.Point<int> f, List<math.Point<int>> hs, int player) {
    final foxDist = _bfsFoxDistance(f, hs);
    final foxMob = legalMovesFor(0, f, hs).length;
    int minHoundRow = 7;
    int maxHoundRow = 0;
    int houndRowSum = 0;
    for (final h in hs) {
      houndRowSum += h.x;
      if (h.x < minHoundRow) minHoundRow = h.x;
      if (h.x > maxHoundRow) maxHoundRow = h.x;
    }
    final spread = maxHoundRow - minHoundRow;
    // Positive = good for Fox, Negative = good for Hounds.
    final foxPerspective =
        -foxDist * 45 + (7 - f.x) * 18 + foxMob * 14 - houndRowSum * 6 + spread * 10;
    return player == 0 ? foxPerspective : -foxPerspective;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'fox': <int>[fox.x, fox.y],
        'hounds': hounds.map((h) => <int>[h.x, h.y]).toList(),
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastTarget':
            lastTarget == null ? null : <int>[lastTarget!.x, lastTarget!.y],
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawFox = json['fox'];
    if (rawFox is List && rawFox.length == 2) {
      fox = math.Point<int>(
        (rawFox[0] as num).toInt(),
        (rawFox[1] as num).toInt(),
      );
    }
    final rawHs = json['hounds'];
    if (rawHs is List && rawHs.length == 4) {
      hounds = rawHs
          .map(
            (e) => math.Point<int>(
              ((e as List)[0] as num).toInt(),
              (e[1] as num).toInt(),
            ),
          )
          .toList();
    }
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawLt = json['lastTarget'];
    lastTarget = (rawLt is List && rawLt.length == 2)
        ? math.Point<int>((rawLt[0] as num).toInt(), (rawLt[1] as num).toInt())
        : null;
  }

  static FoxAndHoundsEngine fromJson(Map<String, dynamic> json) {
    final engine = FoxAndHoundsEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive Fox & Hounds game screen.
class FoxAndHoundsScreen extends StatefulWidget {
  const FoxAndHoundsScreen({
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
  State<FoxAndHoundsScreen> createState() => _FoxAndHoundsScreenState();
}

class _FoxAndHoundsScreenState extends State<FoxAndHoundsScreen> {
  late FoxAndHoundsEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  math.Point<int>? _selectedHound;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.foxAndHounds);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = FoxAndHoundsEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.foxAndHounds);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = FoxAndHoundsEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'fh_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  Future<void> _persistState() async {
    final scores = _engine.scores();
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.foxAndHounds,
        sessionId: _sessionId,
        playerCount: 2,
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
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.foxAndHounds,
          sessionId: _sessionId,
          playerCount: 2,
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
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 440), () {
        if (!mounted || _engine.isFinished) return;
        final m = _engine.chooseBotMove(_difficulty);
        if (m != null) {
          _executeMove(m);
        }
      });
    }
  }

  Future<void> _executeMove(FoxHoundMove move) async {
    if (!_engine.applyMove(move)) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    }

    setState(() {
      _selectedHound = null;
      if (_engine.isFinished) _showVictoryOverlay = true;
    });
    await _persistState();
    _maybeTriggerBot();
  }

  void _handleSquareTap(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_engine.currentPlayer == 0) {
      // Fox is auto-selected; tap any glowing diagonal square.
      final foxMoves = _engine.legalMovesFor(0);
      final match = foxMoves.where((m) => m.toRow == r && m.toCol == c);
      if (match.isNotEmpty) {
        _executeMove(match.first);
      }
      return;
    }

    // Hounds turn (Pass & Play).
    if (_selectedHound != null) {
      final moves = _engine.legalMovesFromSquare(
        _selectedHound!.x,
        _selectedHound!.y,
      );
      final match = moves.where((m) => m.toRow == r && m.toCol == c);
      if (match.isNotEmpty) {
        _executeMove(match.first);
        return;
      }
      if (_selectedHound!.x == r && _selectedHound!.y == c) {
        setState(() => _selectedHound = null);
        return;
      }
    }

    if (_engine.legalMovesFromSquare(r, c).isNotEmpty) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() => _selectedHound = math.Point<int>(r, c));
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo(toHumanTurn: _engine.vsBot)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _selectedHound = null);
      _persistState();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'fh_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedHound = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _persistState();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.foxAndHounds);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final Set<math.Point<int>> targetSquares;
    if (isBotTurn || _engine.isFinished) {
      targetSquares = const <math.Point<int>>{};
    } else if (_engine.currentPlayer == 0) {
      targetSquares = _engine
          .legalMovesFor(0)
          .map((m) => math.Point<int>(m.toRow, m.toCol))
          .toSet();
    } else if (_selectedHound != null) {
      targetSquares = _engine
          .legalMovesFromSquare(_selectedHound!.x, _selectedHound!.y)
          .map((m) => math.Point<int>(m.toRow, m.toCol))
          .toSet();
    } else {
      targetSquares = const <math.Point<int>>{};
    }

    final movableHounds = (!isBotTurn && _engine.currentPlayer == 1)
        ? _engine
            .legalMovesFor(1)
            .map((m) => math.Point<int>(m.fromRow, m.fromCol))
            .toSet()
        : const <math.Point<int>>{};

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = 'Bot Hounds (${_difficulty.label}) are closing in...';
    } else if (_engine.currentPlayer == 0) {
      status = 'Fox Turn · Tap any glowing diagonal square toward Row 1';
    } else {
      status = _selectedHound == null
          ? 'Hounds Turn · Select a Hound to advance downward'
          : 'Tap a glowing forward diagonal square';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores(),
      vsBot: _engine.vsBot,
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == 0
          ? 'The agile Fox escaped past the Hounds in ${_engine.moveCount} moves!'
          : 'The Hounds cornered the Fox in ${_engine.moveCount} moves!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo ? _handleUndo : null,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: 1,
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: ArcadeColors.bgBoard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: activeColor.withValues(alpha: 0.55),
              width: 2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: activeColor.withValues(alpha: 0.14),
                blurRadius: 24,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: List<Widget>.generate(FoxAndHoundsEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(FoxAndHoundsEngine.size, (c) {
                      final isDark = (r + c).isOdd;
                      final pt = math.Point<int>(r, c);
                      final isFox = _engine.fox == pt;
                      final isHound = _engine.hounds.contains(pt);
                      final isTarget = targetSquares.contains(pt);
                      final isSelected = (_engine.currentPlayer == 0 && isFox && !isBotTurn) ||
                          (_selectedHound == pt);
                      final isGoalRow = r == 0 && isDark;

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: isDark ? () => _handleSquareTap(r, c) : null,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? (isTarget
                                      ? activeColor.withValues(alpha: 0.22)
                                      : isGoalRow
                                          ? ArcadeColors.cyan.withValues(alpha: 0.09)
                                          : const Color(0xFF141E33))
                                  : const Color(0xFF0A0F1B),
                              border: isSelected
                                  ? Border.all(color: Colors.white, width: 1.8)
                                  : isTarget
                                      ? Border.all(
                                          color: activeColor.withValues(alpha: 0.85),
                                          width: 1.5,
                                        )
                                      : null,
                            ),
                            child: Center(
                              child: isFox
                                  ? _TacticsToken(
                                      color: ArcadeColors.playerColor(0),
                                      icon: Icons.bolt_rounded,
                                      isSelected: !isBotTurn && _engine.currentPlayer == 0,
                                    )
                                  : isHound
                                      ? _TacticsToken(
                                          color: ArcadeColors.playerColor(1),
                                          icon: Icons.shield_rounded,
                                          isSelected: _selectedHound == pt,
                                          isMovable: movableHounds.contains(pt),
                                        )
                                      : isTarget
                                          ? FractionallySizedBox(
                                              widthFactor: 0.34,
                                              heightFactor: 0.34,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: activeColor.withValues(alpha: 0.85),
                                                ),
                                              ),
                                            )
                                          : isGoalRow
                                              ? Icon(
                                                  Icons.flag_rounded,
                                                  size: 13,
                                                  color: ArcadeColors.cyan.withValues(alpha: 0.35),
                                                )
                                              : null,
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _TacticsToken extends StatelessWidget {
  const _TacticsToken({
    required this.color,
    required this.icon,
    this.isSelected = false,
    this.isMovable = false,
  });

  final Color color;
  final IconData icon;
  final bool isSelected;
  final bool isMovable;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: 0.74,
      heightFactor: 0.74,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.35),
            colors: <Color>[
              Colors.white.withValues(alpha: 0.7),
              color,
              Color.lerp(color, Colors.black, 0.38)!,
            ],
            stops: const <double>[0.0, 0.44, 1.0],
          ),
          border: Border.all(
            color: isSelected
                ? Colors.white
                : isMovable
                    ? Colors.white.withValues(alpha: 0.65)
                    : Colors.black.withValues(alpha: 0.35),
            width: isSelected ? 2.2 : 1.2,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: color.withValues(alpha: isSelected ? 0.75 : 0.4),
              blurRadius: isSelected ? 12 : 6,
            ),
          ],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, color: ArcadeColors.bgDeep),
          ),
        ),
      ),
    );
  }
}
