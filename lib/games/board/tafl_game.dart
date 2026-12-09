import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

enum TaflPiece {
  defender,
  king,
  attacker;

  int get owner => this == attacker ? 1 : 0;
}

class TaflMove {
  const TaflMove({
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

/// Pure Dart engine & 3-tier AI for 7×7 Viking Tafl (Brandubh).
class TaflEngine {
  TaflEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 7;
  static const math.Point<int> throne = math.Point<int>(3, 3);
  static const List<math.Point<int>> corners = <math.Point<int>>[
    math.Point<int>(0, 0),
    math.Point<int>(0, 6),
    math.Point<int>(6, 0),
    math.Point<int>(6, 6),
  ];

  bool vsBot;
  late List<List<TaflPiece?>> board;
  late List<int> scores;
  int currentPlayer = 0; // 0 = Defenders + King, 1 = Attackers
  int moveCount = 0;
  int quietMoves = 0;
  bool isFinished = false;
  int? winnerIndex;
  math.Point<int>? lastTarget;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  static bool isCorner(int r, int c) =>
      (r == 0 || r == size - 1) && (c == 0 || c == size - 1);

  static bool isThrone(int r, int c) => r == 3 && c == 3;

  static bool isRestricted(int r, int c) => isCorner(r, c) || isThrone(r, c);

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<TaflPiece?>>.generate(
      size,
      (_) => List<TaflPiece?>.filled(size, null),
    );
    // Defenders + King
    board[3][3] = TaflPiece.king;
    board[2][3] = TaflPiece.defender;
    board[4][3] = TaflPiece.defender;
    board[3][2] = TaflPiece.defender;
    board[3][4] = TaflPiece.defender;

    // 8 Attackers
    board[0][3] = TaflPiece.attacker;
    board[1][3] = TaflPiece.attacker;
    board[6][3] = TaflPiece.attacker;
    board[5][3] = TaflPiece.attacker;
    board[3][0] = TaflPiece.attacker;
    board[3][1] = TaflPiece.attacker;
    board[3][6] = TaflPiece.attacker;
    board[3][5] = TaflPiece.attacker;

    scores = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    quietMoves = 0;
    isFinished = false;
    winnerIndex = null;
    lastTarget = null;
    _undoStack.clear();
  }

  List<TaflMove> legalMovesFrom(
    int r,
    int c, [
    List<List<TaflPiece?>>? customBoard,
  ]) {
    final b = customBoard ?? board;
    final piece = b[r][c];
    if (piece == null) return const <TaflMove>[];

    final moves = <TaflMove>[];
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];
    for (final d in dirs) {
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        if (b[nr][nc] != null) break;
        if (piece != TaflPiece.king && isRestricted(nr, nc)) {
          // Non-king pieces may pass through empty throne, not land on restricted tiles.
          if (isThrone(nr, nc)) {
            nr += d[0];
            nc += d[1];
            continue;
          }
          break;
        }
        moves.add(TaflMove(fromRow: r, fromCol: c, toRow: nr, toCol: nc));
        nr += d[0];
        nc += d[1];
      }
    }
    return moves;
  }

  List<TaflMove> legalMovesFor(int player, [List<List<TaflPiece?>>? customBoard]) {
    final b = customBoard ?? board;
    final all = <TaflMove>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final p = b[r][c];
        if (p != null && p.owner == player) {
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

  bool _isHostileAnchor(
    List<List<TaflPiece?>> b,
    int r,
    int c,
    int capturingPlayer,
  ) {
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    final p = b[r][c];
    if (p != null && p.owner == capturingPlayer) return true;
    if (isCorner(r, c)) return true;
    if (isThrone(r, c) && (p == null || capturingPlayer == 0)) return true;
    return false;
  }

  bool _isKingNearThrone(int kr, int kc) =>
      (kr - 3).abs() + (kc - 3).abs() <= 1;

  bool _isKingCapturedOnFourSides(List<List<TaflPiece?>> b, int kr, int kc) {
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];
    for (final d in dirs) {
      final nr = kr + d[0];
      final nc = kc + d[1];
      if (nr < 0 || nr >= size || nc < 0 || nc >= size) return false;
      final p = b[nr][nc];
      final hostile = p == TaflPiece.attacker || isThrone(nr, nc) || isCorner(nr, nc);
      if (!hostile) return false;
    }
    return true;
  }

  ({int capturedCount, bool kingCaptured}) _resolveCaptures(
    List<List<TaflPiece?>> b,
    int movedR,
    int movedC,
    int player,
  ) {
    int captured = 0;
    bool kingCaptured = false;
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];

    for (final d in dirs) {
      final nr = movedR + d[0];
      final nc = movedC + d[1];
      if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
      final adj = b[nr][nc];
      if (adj == null || adj.owner == player) continue;

      if (adj == TaflPiece.king) {
        if (_isKingNearThrone(nr, nc)) {
          if (_isKingCapturedOnFourSides(b, nr, nc)) {
            b[nr][nc] = null;
            kingCaptured = true;
          }
        } else {
          final ar = nr + d[0];
          final ac = nc + d[1];
          if (_isHostileAnchor(b, ar, ac, 1)) {
            b[nr][nc] = null;
            kingCaptured = true;
          }
        }
      } else {
        final ar = nr + d[0];
        final ac = nc + d[1];
        if (_isHostileAnchor(b, ar, ac, player)) {
          b[nr][nc] = null;
          captured++;
        }
      }
    }
    return (capturedCount: captured, kingCaptured: kingCaptured);
  }

  /// Applies move; returns number of enemy pieces captured (or -1 if invalid).
  int applyMove(TaflMove move) {
    if (isFinished) return -1;
    final piece = board[move.fromRow][move.fromCol];
    if (piece == null || piece.owner != currentPlayer) return -1;
    final legal = legalMovesFrom(move.fromRow, move.fromCol);
    final ok = legal.any((m) => m.toRow == move.toRow && m.toCol == move.toCol);
    if (!ok) return -1;

    _pushUndo();
    board[move.fromRow][move.fromCol] = null;
    board[move.toRow][move.toCol] = piece;
    lastTarget = math.Point<int>(move.toRow, move.toCol);
    moveCount++;

    // King escaped to corner sanctuary?
    if (piece == TaflPiece.king && isCorner(move.toRow, move.toCol)) {
      scores[0] += 5;
      isFinished = true;
      winnerIndex = 0;
      return 0;
    }

    final res = _resolveCaptures(board, move.toRow, move.toCol, currentPlayer);
    scores[currentPlayer] += res.capturedCount;
    if (res.kingCaptured) {
      scores[1] += 5;
      isFinished = true;
      winnerIndex = 1;
      return res.capturedCount + 1;
    }

    if (res.capturedCount > 0) {
      quietMoves = 0;
    } else {
      quietMoves++;
    }

    final next = 1 - currentPlayer;
    currentPlayer = next;
    if (legalMovesFor(next).isEmpty) {
      isFinished = true;
      winnerIndex = 1 - next;
      return res.capturedCount;
    }

    if (quietMoves >= 80) {
      isFinished = true;
      winnerIndex = null;
    }
    return res.capturedCount;
  }

  TaflMove? chooseBotMove(BotDifficulty difficulty) {
    final moves = legalMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      return moves[rng.nextInt(moves.length)];
    }

    if (difficulty == BotDifficulty.hard) {
      int bestScore = -999999;
      final best = <TaflMove>[];
      for (final m in moves) {
        final copy = _copyBoard(board);
        final piece = copy[m.fromRow][m.fromCol]!;
        copy[m.fromRow][m.fromCol] = null;
        copy[m.toRow][m.toCol] = piece;
        if (piece == TaflPiece.king && isCorner(m.toRow, m.toCol)) {
          if (currentPlayer == 0) return m;
        }
        final res = _resolveCaptures(copy, m.toRow, m.toCol, currentPlayer);
        if (res.kingCaptured && currentPlayer == 1) return m;
        final s = _evaluate(copy, currentPlayer);
        if (s > bestScore) {
          bestScore = s;
          best
            ..clear()
            ..add(m);
        } else if (s == bestScore) {
          best.add(m);
        }
      }
      return best[rng.nextInt(best.length)];
    }

    // Super Hard: depth-2 alpha-beta minimax.
    int bestScore = -999999;
    final best = <TaflMove>[];
    int alpha = -999999;
    const int beta = 999999;

    for (final m in moves) {
      final copy = _copyBoard(board);
      final piece = copy[m.fromRow][m.fromCol]!;
      copy[m.fromRow][m.fromCol] = null;
      copy[m.toRow][m.toCol] = piece;
      if (piece == TaflPiece.king && isCorner(m.toRow, m.toCol)) {
        if (currentPlayer == 0) return m;
      }
      final res = _resolveCaptures(copy, m.toRow, m.toCol, currentPlayer);
      if (res.kingCaptured && currentPlayer == 1) return m;

      final score = -_alphaBeta(copy, 1 - currentPlayer, 1, -beta, -alpha);
      if (score > bestScore) {
        bestScore = score;
        best
          ..clear()
          ..add(m);
      } else if (score == bestScore) {
        best.add(m);
      }
      if (bestScore > alpha) alpha = bestScore;
    }
    return best[rng.nextInt(best.length)];
  }

  List<List<TaflPiece?>> _copyBoard(List<List<TaflPiece?>> src) =>
      List<List<TaflPiece?>>.generate(
        size,
        (r) => List<TaflPiece?>.from(src[r]),
      );

  int _alphaBeta(
    List<List<TaflPiece?>> b,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    final moves = legalMovesFor(player, b);
    if (moves.isEmpty) return -40000 - depth * 50;
    if (depth <= 0) return _evaluate(b, player);

    // Limit branching on wide open boards to keep AI responsive (<15ms).
    final limit = moves.length > 26 ? 26 : moves.length;
    int best = -999999;
    for (int i = 0; i < limit; i++) {
      final m = moves[i];
      final copy = _copyBoard(b);
      final piece = copy[m.fromRow][m.fromCol]!;
      copy[m.fromRow][m.fromCol] = null;
      copy[m.toRow][m.toCol] = piece;
      if (piece == TaflPiece.king && isCorner(m.toRow, m.toCol)) {
        return player == 0 ? 50000 : -50000;
      }
      final res = _resolveCaptures(copy, m.toRow, m.toCol, player);
      if (res.kingCaptured) {
        return player == 1 ? 50000 : -50000;
      }
      final val = -_alphaBeta(copy, 1 - player, depth - 1, -beta, -alpha);
      if (val > best) best = val;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _evaluate(List<List<TaflPiece?>> b, int player) {
    int defenders = 0;
    int attackers = 0;
    int kr = -1;
    int kc = -1;

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final p = b[r][c];
        if (p == TaflPiece.defender) {
          defenders++;
        } else if (p == TaflPiece.attacker) {
          attackers++;
        } else if (p == TaflPiece.king) {
          kr = r;
          kc = c;
        }
      }
    }

    if (kr == -1) return player == 1 ? 45000 : -45000;
    if (isCorner(kr, kc)) return player == 0 ? 45000 : -45000;

    // Count open corner paths for King + distance to nearest corner.
    int kingEscapeMoves = 0;
    for (final m in legalMovesFrom(kr, kc, b)) {
      if (isCorner(m.toRow, m.toCol)) kingEscapeMoves += 3;
      if (m.toRow == 0 || m.toRow == 6 || m.toCol == 0 || m.toCol == 6) {
        kingEscapeMoves++;
      }
    }
    int minCornerDist = 99;
    for (final corner in corners) {
      final d = (kr - corner.x).abs() + (kc - corner.y).abs();
      if (d < minCornerDist) minCornerDist = d;
    }

    // Count attackers adjacent to King.
    int adjAttackers = 0;
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];
    for (final d in dirs) {
      final nr = kr + d[0];
      final nc = kc + d[1];
      if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        if (b[nr][nc] == TaflPiece.attacker) adjAttackers++;
      }
    }

    final defenderPerspective = defenders * 32 -
        attackers * 22 +
        kingEscapeMoves * 26 -
        minCornerDist * 10 -
        adjAttackers * 28;
    return player == 0 ? defenderPerspective : -defenderPerspective;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'board': board
            .map((row) => row.map((c) => c?.name).toList())
            .toList(),
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'quietMoves': quietMoves,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastTarget':
            lastTarget == null ? null : <int>[lastTarget!.x, lastTarget!.y],
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == size) {
      board = rawBoard.map((row) {
        return (row as List).map((cell) {
          if (cell == null) return null;
          return TaflPiece.values.firstWhere(
            (e) => e.name == cell,
            orElse: () => TaflPiece.defender,
          );
        }).toList();
      }).toList();
    }
    final rawScores = json['scores'];
    if (rawScores is List && rawScores.length == 2) {
      scores = rawScores.map((e) => (e as num).toInt()).toList();
    }
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    quietMoves = ((json['quietMoves'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawLt = json['lastTarget'];
    lastTarget = (rawLt is List && rawLt.length == 2)
        ? math.Point<int>((rawLt[0] as num).toInt(), (rawLt[1] as num).toInt())
        : null;
  }

  static TaflEngine fromJson(Map<String, dynamic> json) {
    final engine = TaflEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive 7×7 Viking Tafl (Hnefatafl) game screen.
class TaflScreen extends StatefulWidget {
  const TaflScreen({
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
  State<TaflScreen> createState() => _TaflScreenState();
}

class _TaflScreenState extends State<TaflScreen> {
  late TaflEngine _engine;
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
    widget.cache.markGameOpened(GameId.tafl);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = TaflEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.tafl);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = TaflEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'tafl_${DateTime.now().millisecondsSinceEpoch}';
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
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.tafl,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.tafl,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: List<int>.from(_engine.scores),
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
      _botTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) _executeMove(move);
      });
    }
  }

  Future<void> _executeMove(TaflMove move) async {
    final captured = _engine.applyMove(move);
    if (captured < 0) return;

    if (captured > 0) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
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

    final p = _engine.board[r][c];
    if (p != null &&
        p.owner == _engine.currentPlayer &&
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
      _sessionId = 'tafl_${DateTime.now().millisecondsSinceEpoch}';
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
    final meta = GameCatalog.byId(GameId.tafl);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final targets = (!isBotTurn && !_engine.isFinished && _selected != null)
        ? _engine
            .legalMovesFrom(_selected!.x, _selected!.y)
            .map((m) => math.Point<int>(m.toRow, m.toCol))
            .toSet()
        : const <math.Point<int>>{};

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = 'Bot Raiders (${_difficulty.label}) are closing the siege...';
    } else if (_engine.currentPlayer == 0) {
      status = _selected == null
          ? 'Defenders · Escort the Golden King to any corner sanctuary'
          : 'Tap a glowing orthogonal square';
    } else {
      status = _selected == null
          ? 'Attackers · Sandwich Defenders or surround the King'
          : 'Tap a glowing orthogonal square';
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
      scores: List<int>.from(_engine.scores),
      vsBot: _engine.vsBot,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'The siege ended in a standoff!'
          : _engine.winnerIndex == 0
              ? 'The Golden King escaped to a corner sanctuary in ${_engine.moveCount} moves!'
              : 'The Viking Raiders captured the King in ${_engine.moveCount} moves!',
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
              children: List<Widget>.generate(TaflEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(TaflEngine.size, (c) {
                      final pt = math.Point<int>(r, c);
                      final piece = _engine.board[r][c];
                      final isCorner = TaflEngine.isCorner(r, c);
                      final isThrone = TaflEngine.isThrone(r, c);
                      final isSelected = _selected == pt;
                      final isTarget = targets.contains(pt);
                      final wasLast = _engine.lastTarget == pt;

                      Color bg = (r + c).isEven
                          ? const Color(0xFF131D32)
                          : const Color(0xFF0E1526);
                      if (isCorner) {
                        bg = ArcadeColors.amber.withValues(alpha: 0.16);
                      } else if (isThrone) {
                        bg = ArcadeColors.violet.withValues(alpha: 0.18);
                      }
                      if (isTarget) {
                        bg = activeColor.withValues(alpha: 0.25);
                      } else if (wasLast) {
                        bg = Color.lerp(bg, Colors.white, 0.08)!;
                      }

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleTap(r, c),
                          child: Container(
                            decoration: BoxDecoration(
                              color: bg,
                              border: Border.all(
                                color: isSelected
                                    ? Colors.white
                                    : isTarget
                                        ? activeColor.withValues(alpha: 0.85)
                                        : isCorner
                                            ? ArcadeColors.amber.withValues(alpha: 0.45)
                                            : isThrone
                                                ? ArcadeColors.violet.withValues(alpha: 0.45)
                                                : Colors.white.withValues(alpha: 0.07),
                                width: isSelected || isTarget ? 1.8 : 0.7,
                              ),
                            ),
                            child: Center(
                              child: piece != null
                                  ? _TaflToken(
                                      piece: piece,
                                      isSelected: isSelected,
                                      canSelect: !isBotTurn &&
                                          piece.owner == _engine.currentPlayer,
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
                                      : isCorner
                                          ? Icon(
                                              Icons.fort_rounded,
                                              size: 16,
                                              color: ArcadeColors.amber.withValues(alpha: 0.55),
                                            )
                                          : isThrone
                                              ? Icon(
                                                  Icons.shield_moon_rounded,
                                                  size: 16,
                                                  color: ArcadeColors.violet.withValues(alpha: 0.55),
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

class _TaflToken extends StatelessWidget {
  const _TaflToken({
    required this.piece,
    required this.isSelected,
    required this.canSelect,
  });

  final TaflPiece piece;
  final bool isSelected;
  final bool canSelect;

  @override
  Widget build(BuildContext context) {
    final isKing = piece == TaflPiece.king;
    final color = isKing
        ? ArcadeColors.amber
        : ArcadeColors.playerColor(piece.owner);

    return FractionallySizedBox(
      widthFactor: isKing ? 0.82 : 0.72,
      heightFactor: isKing ? 0.82 : 0.72,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.35),
            colors: <Color>[
              Colors.white.withValues(alpha: 0.78),
              color,
              Color.lerp(color, Colors.black, 0.36)!,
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
          boxShadow: isKing || isSelected
              ? <BoxShadow>[
                  BoxShadow(
                    color: color.withValues(alpha: isSelected ? 0.85 : 0.55),
                    blurRadius: isSelected ? 12 : 8,
                  ),
                ]
              : null,
        ),
        child: isKing
            ? const FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.all(5),
                  child: Icon(Icons.workspace_premium_rounded, color: ArcadeColors.bgDeep),
                ),
              )
            : null,
      ),
    );
  }
}
