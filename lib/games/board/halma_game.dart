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

class HalmaMove {
  const HalmaMove({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
    required this.hopCount,
    this.path = const <math.Point<int>>[],
  });

  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  final int hopCount;
  final List<math.Point<int>> path;
}

/// Pure Dart engine & 3-tier distance-progress AI for 8×8 Halma (6-piece camps).
class HalmaEngine {
  HalmaEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 8;

  static const List<math.Point<int>> p0StartCamp = <math.Point<int>>[
    math.Point<int>(7, 0),
    math.Point<int>(7, 1),
    math.Point<int>(7, 2),
    math.Point<int>(6, 0),
    math.Point<int>(6, 1),
    math.Point<int>(5, 0),
  ];

  static const List<math.Point<int>> p1StartCamp = <math.Point<int>>[
    math.Point<int>(0, 7),
    math.Point<int>(0, 6),
    math.Point<int>(0, 5),
    math.Point<int>(1, 7),
    math.Point<int>(1, 6),
    math.Point<int>(2, 7),
  ];

  static List<math.Point<int>> targetCampFor(int player) =>
      player == 0 ? p1StartCamp : p0StartCamp;

  bool vsBot;
  late List<List<int?>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  List<math.Point<int>> lastPath = const <math.Point<int>>[];
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int?>>.generate(
      size,
      (_) => List<int?>.filled(size, null),
    );
    for (final pt in p0StartCamp) {
      board[pt.x][pt.y] = 0;
    }
    for (final pt in p1StartCamp) {
      board[pt.x][pt.y] = 1;
    }
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastPath = const <math.Point<int>>[];
    _undoStack.clear();
  }

  List<int> campScores() {
    int p0 = 0;
    int p1 = 0;
    for (final pt in p1StartCamp) {
      if (board[pt.x][pt.y] == 0) p0++;
    }
    for (final pt in p0StartCamp) {
      if (board[pt.x][pt.y] == 1) p1++;
    }
    return <int>[p0, p1];
  }

  List<HalmaMove> legalMovesFrom(
    int r,
    int c, [
    List<List<int?>>? customBoard,
  ]) {
    final b = customBoard ?? board;
    if (b[r][c] == null) return const <HalmaMove>[];

    final moves = <HalmaMove>[];
    final visited = List<bool>.filled(size * size, false);
    visited[r * size + c] = true;

    // 1-step adjacent moves in all 8 directions.
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        if (dr == 0 && dc == 0) continue;
        final nr = r + dr;
        final nc = c + dc;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size && b[nr][nc] == null) {
          visited[nr * size + nc] = true;
          moves.add(
            HalmaMove(
              fromRow: r,
              fromCol: c,
              toRow: nr,
              toCol: nc,
              hopCount: 0,
              path: <math.Point<int>>[
                math.Point<int>(r, c),
                math.Point<int>(nr, nc),
              ],
            ),
          );
        }
      }
    }

    // BFS multi-hop chain leaps over any piece (ally or enemy).
    final q = Queue<({int r, int c, int hops, List<math.Point<int>> path})>();
    q.add((
      r: r,
      c: c,
      hops: 0,
      path: <math.Point<int>>[math.Point<int>(r, c)],
    ));
    final jumpVisited = List<bool>.filled(size * size, false);
    jumpVisited[r * size + c] = true;

    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      for (int dr = -1; dr <= 1; dr++) {
        for (int dc = -1; dc <= 1; dc++) {
          if (dr == 0 && dc == 0) continue;
          final mr = cur.r + dr;
          final mc = cur.c + dc;
          final jr = cur.r + dr * 2;
          final jc = cur.c + dc * 2;
          if (jr < 0 || jr >= size || jc < 0 || jc >= size) continue;
          if (b[mr][mc] != null &&
              b[jr][jc] == null &&
              !jumpVisited[jr * size + jc]) {
            jumpVisited[jr * size + jc] = true;
            final nextPath = <math.Point<int>>[
              ...cur.path,
              math.Point<int>(jr, jc),
            ];
            moves.add(
              HalmaMove(
                fromRow: r,
                fromCol: c,
                toRow: jr,
                toCol: jc,
                hopCount: cur.hops + 1,
                path: nextPath,
              ),
            );
            q.add((r: jr, c: jc, hops: cur.hops + 1, path: nextPath));
          }
        }
      }
    }
    return moves;
  }

  List<HalmaMove> legalMovesFor(int player, [List<List<int?>>? customBoard]) {
    final b = customBoard ?? board;
    final all = <HalmaMove>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] == player) {
          all.addAll(legalMovesFrom(r, c, b));
        }
      }
    }
    return all;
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

  bool applyMove(HalmaMove move) {
    if (isFinished) return false;
    if (board[move.fromRow][move.fromCol] != currentPlayer) return false;
    if (board[move.toRow][move.toCol] != null) return false;

    _pushUndo();
    board[move.fromRow][move.fromCol] = null;
    board[move.toRow][move.toCol] = currentPlayer;
    lastPath = move.path;
    moveCount++;

    final goal = targetCampFor(currentPlayer);
    final won = goal.every((pt) => board[pt.x][pt.y] == currentPlayer);
    if (won) {
      isFinished = true;
      winnerIndex = currentPlayer;
      return true;
    }

    if (moveCount >= 180) {
      isFinished = true;
      final sc = campScores();
      if (sc[0] != sc[1]) {
        winnerIndex = sc[0] > sc[1] ? 0 : 1;
      } else {
        winnerIndex = null;
      }
      return true;
    }

    currentPlayer = 1 - currentPlayer;
    return true;
  }

  HalmaMove? chooseBotMove(BotDifficulty difficulty) {
    final moves = legalMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      // Pick randomly among forward-progressing or random moves.
      final scored = moves.map((m) {
        board[m.fromRow][m.fromCol] = null;
        board[m.toRow][m.toCol] = currentPlayer;
        final s = _evaluate(board, currentPlayer);
        board[m.toRow][m.toCol] = null;
        board[m.fromRow][m.fromCol] = currentPlayer;
        return (m: m, s: s);
      }).toList()
        ..sort((a, b) => b.s.compareTo(a.s));
      final pool = math.max(1, (scored.length * 0.55).ceil());
      return scored[rng.nextInt(pool)].m;
    }

    if (difficulty == BotDifficulty.hard) {
      double bestScore = -1e9;
      final best = <HalmaMove>[];
      for (final m in moves) {
        board[m.fromRow][m.fromCol] = null;
        board[m.toRow][m.toCol] = currentPlayer;
        final s = _evaluate(board, currentPlayer);
        board[m.toRow][m.toCol] = null;
        board[m.fromRow][m.fromCol] = currentPlayer;
        if (s > bestScore + 1e-6) {
          bestScore = s;
          best
            ..clear()
            ..add(m);
        } else if ((s - bestScore).abs() <= 1e-6) {
          best.add(m);
        }
      }
      return best[rng.nextInt(best.length)];
    }

    // Super Hard: 2-ply lookahead over top candidate moves.
    final ranked = moves.map((m) {
      board[m.fromRow][m.fromCol] = null;
      board[m.toRow][m.toCol] = currentPlayer;
      final s = _evaluate(board, currentPlayer);
      board[m.toRow][m.toCol] = null;
      board[m.fromRow][m.fromCol] = currentPlayer;
      return (m: m, s: s);
    }).toList()
      ..sort((a, b) => b.s.compareTo(a.s));

    final topN = ranked.take(14).toList();
    double bestScore = -1e9;
    final bestMoves = <HalmaMove>[];
    final enemy = 1 - currentPlayer;

    for (final item in topN) {
      final m = item.m;
      board[m.fromRow][m.fromCol] = null;
      board[m.toRow][m.toCol] = currentPlayer;

      final goal = targetCampFor(currentPlayer);
      if (goal.every((pt) => board[pt.x][pt.y] == currentPlayer)) {
        board[m.toRow][m.toCol] = null;
        board[m.fromRow][m.fromCol] = currentPlayer;
        return m;
      }

      // Estimate enemy's best reply.
      final enemyMoves = legalMovesFor(enemy);
      double worstForMe = 1e9;
      for (final em in enemyMoves) {
        board[em.fromRow][em.fromCol] = null;
        board[em.toRow][em.toCol] = enemy;
        final val = _evaluate(board, currentPlayer) - _evaluate(board, enemy) * 0.55;
        board[em.toRow][em.toCol] = null;
        board[em.fromRow][em.fromCol] = enemy;
        if (val < worstForMe) worstForMe = val;
      }
      if (enemyMoves.isEmpty) {
        worstForMe = _evaluate(board, currentPlayer);
      }

      board[m.toRow][m.toCol] = null;
      board[m.fromRow][m.fromCol] = currentPlayer;

      if (worstForMe > bestScore + 1e-6) {
        bestScore = worstForMe;
        bestMoves
          ..clear()
          ..add(m);
      } else if ((worstForMe - bestScore).abs() <= 1e-6) {
        bestMoves.add(m);
      }
    }
    return bestMoves[rng.nextInt(bestMoves.length)];
  }

  double _evaluate(List<List<int?>> b, int player) {
    final targetCorner =
        player == 0 ? const math.Point<int>(0, 7) : const math.Point<int>(7, 0);
    final goalSet = targetCampFor(player);
    final startSet = player == 0 ? p0StartCamp : p1StartCamp;

    double distSum = 0;
    double maxDist = 0;
    int inGoal = 0;
    int stuckInStart = 0;
    int bridgeLinks = 0;

    final pieces = <math.Point<int>>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] == player) {
          pieces.add(math.Point<int>(r, c));
        }
      }
    }

    for (final p in pieces) {
      final dx = (p.x - targetCorner.x).abs();
      final dy = (p.y - targetCorner.y).abs();
      final euclid = math.sqrt(dx * dx + dy * dy);
      final cheb = math.max(dx, dy).toDouble();
      final d = euclid * 0.7 + cheb * 0.3;
      distSum += d;
      if (d > maxDist) maxDist = d;

      if (goalSet.contains(p)) {
        inGoal++;
      } else if (startSet.contains(p)) {
        stuckInStart++;
      }
    }

    // Reward pieces spaced at distance 2 (ladder bridges for multi-hop leaps).
    for (int i = 0; i < pieces.length; i++) {
      for (int j = i + 1; j < pieces.length; j++) {
        final dr = (pieces[i].x - pieces[j].x).abs();
        final dc = (pieces[i].y - pieces[j].y).abs();
        if ((dr == 2 && dc == 0) ||
            (dr == 0 && dc == 2) ||
            (dr == 2 && dc == 2)) {
          bridgeLinks++;
        }
      }
    }

    return -distSum * 14.0 -
        maxDist * 6.5 +
        inGoal * 26.0 -
        stuckInStart * 9.0 +
        bridgeLinks * 2.2;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'board': board,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastPath': lastPath.map((p) => <int>[p.x, p.y]).toList(),
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == size) {
      board = rawBoard
          .map(
            (row) => (row as List)
                .map((cell) => cell == null ? null : (cell as num).toInt())
                .toList(),
          )
          .toList();
    }
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawPath = json['lastPath'];
    lastPath = rawPath is List
        ? rawPath
            .map(
              (e) => math.Point<int>(
                ((e as List)[0] as num).toInt(),
                (e[1] as num).toInt(),
              ),
            )
            .toList()
        : const <math.Point<int>>[];
  }

  static HalmaEngine fromJson(Map<String, dynamic> json) {
    final engine = HalmaEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive Halma Hop game screen.
class HalmaScreen extends StatefulWidget {
  const HalmaScreen({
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
  State<HalmaScreen> createState() => _HalmaScreenState();
}

class _HalmaScreenState extends State<HalmaScreen> {
  late HalmaEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  math.Point<int>? _selected;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.halma);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = HalmaEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.halma);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = HalmaEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'hal_${DateTime.now().millisecondsSinceEpoch}';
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
    final scores = _engine.campScores();
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.halma,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: scores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.halma,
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
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) _executeMove(move);
      });
    }
  }

  Future<void> _executeMove(HalmaMove move) async {
    if (!_engine.applyMove(move)) return;
    if (move.hopCount >= 2) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    }

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    }

    setState(() {
      _selected = null;
      if (_engine.isFinished) _showVictoryOverlay = true;
    });
    await _persistState();
    _maybeTriggerBot();
  }

  void _handleTap(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_selected != null) {
      final moves = _engine.legalMovesFrom(_selected!.x, _selected!.y);
      final match = moves.where((m) => m.toRow == r && m.toCol == c);
      if (match.isNotEmpty) {
        _executeMove(match.first);
        return;
      }
      if (_selected!.x == r && _selected!.y == c) {
        setState(() => _selected = null);
        return;
      }
    }

    if (_engine.board[r][c] == _engine.currentPlayer &&
        _engine.legalMovesFrom(r, c).isNotEmpty) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() => _selected = math.Point<int>(r, c));
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo(toHumanTurn: _engine.vsBot)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _selected = null);
      _persistState();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'hal_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selected = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _persistState();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.halma);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final Map<math.Point<int>, HalmaMove> targetMap =
        <math.Point<int>, HalmaMove>{};
    if (!isBotTurn && !_engine.isFinished && _selected != null) {
      for (final m in _engine.legalMovesFrom(_selected!.x, _selected!.y)) {
        targetMap[math.Point<int>(m.toRow, m.toCol)] = m;
      }
    }

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = 'Bot (${_difficulty.label}) is hopping...';
    } else if (_selected == null) {
      status = 'Race to the opposite corner! Tap any piece to view hops';
    } else {
      status = 'Tap a glowing square or multi-hop target (2×, 3×...)';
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
      scores: _engine.campScores(),
      vsBot: _engine.vsBot,
      scoreUnit: '/6',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Halma race ended in a tie!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} filled the target camp in ${_engine.moveCount} moves!',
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
              children: List<Widget>.generate(HalmaEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(HalmaEngine.size, (c) {
                      final pt = math.Point<int>(r, c);
                      final owner = _engine.board[r][c];
                      final isP0Home = HalmaEngine.p0StartCamp.contains(pt);
                      final isP1Home = HalmaEngine.p1StartCamp.contains(pt);
                      final isSelected = _selected == pt;
                      final targetMove = targetMap[pt];
                      final isLastPath = _engine.lastPath.contains(pt);

                      Color cellBg = (r + c).isEven
                          ? const Color(0xFF131B2E)
                          : const Color(0xFF0E1525);
                      if (isP0Home) {
                        cellBg = ArcadeColors.playerColor(0).withValues(alpha: 0.12);
                      } else if (isP1Home) {
                        cellBg = ArcadeColors.playerColor(1).withValues(alpha: 0.12);
                      }
                      if (targetMove != null) {
                        cellBg = activeColor.withValues(alpha: 0.24);
                      } else if (isLastPath) {
                        cellBg = Color.lerp(cellBg, Colors.white, 0.08)!;
                      }

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleTap(r, c),
                          child: Container(
                            decoration: BoxDecoration(
                              color: cellBg,
                              border: Border.all(
                                color: isSelected
                                    ? Colors.white
                                    : targetMove != null
                                        ? activeColor.withValues(alpha: 0.85)
                                        : Colors.white.withValues(alpha: 0.06),
                                width: isSelected
                                    ? 2
                                    : targetMove != null
                                        ? 1.5
                                        : 0.6,
                              ),
                            ),
                            child: Center(
                              child: owner != null
                                  ? _HalmaDisc(
                                      color: ArcadeColors.playerColor(owner),
                                      isSelected: isSelected,
                                      canSelect: !isBotTurn &&
                                          owner == _engine.currentPlayer,
                                    )
                                  : targetMove != null
                                      ? (targetMove.hopCount >= 2
                                          ? Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: activeColor,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                '${targetMove.hopCount}×',
                                                style: const TextStyle(
                                                  color: ArcadeColors.bgDeep,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            )
                                          : FractionallySizedBox(
                                              widthFactor: 0.36,
                                              heightFactor: 0.36,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: activeColor
                                                      .withValues(alpha: 0.85),
                                                ),
                                              ),
                                            ))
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

class _HalmaDisc extends StatelessWidget {
  const _HalmaDisc({
    required this.color,
    required this.isSelected,
    required this.canSelect,
  });

  final Color color;
  final bool isSelected;
  final bool canSelect;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: 0.72,
      heightFactor: 0.72,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.35),
            colors: <Color>[
              Colors.white.withValues(alpha: 0.72),
              color,
              Color.lerp(color, Colors.black, 0.38)!,
            ],
            stops: const <double>[0.0, 0.44, 1.0],
          ),
          border: Border.all(
            color: isSelected
                ? Colors.white
                : canSelect
                    ? Colors.white.withValues(alpha: 0.65)
                    : Colors.black.withValues(alpha: 0.35),
            width: isSelected ? 2.2 : 1.1,
          ),
          boxShadow: isSelected
              ? <BoxShadow>[
                  BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: 10),
                ]
              : null,
        ),
      ),
    );
  }
}
