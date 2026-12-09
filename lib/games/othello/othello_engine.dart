import 'dart:math' as math;
import '../../core/models/game_meta.dart';

/// Result of placing a disc in Othello so the UI can animate staggered 3D flips.
class OthelloMoveResult {
  const OthelloMoveResult({
    required this.row,
    required this.col,
    required this.player,
    required this.flipped,
    required this.opponentPassed,
  });

  final int row;
  final int col;
  final int player;
  final List<math.Point<int>> flipped;
  final bool opponentPassed;
}

/// Pure Dart engine for 8×8 Othello / Reversi with positional AI.
class OthelloEngine {
  OthelloEngine({this.vsBot = false}) {
    _initBoard();
  }

  static const int size = 8;
  static const List<List<int>> _dirs = <List<int>>[
    <int>[-1, -1],
    <int>[-1, 0],
    <int>[-1, 1],
    <int>[0, -1],
    <int>[0, 1],
    <int>[1, -1],
    <int>[1, 0],
    <int>[1, 1],
  ];

  static const List<List<int>> _weights = <List<int>>[
    <int>[120, -25, 20, 10, 10, 20, -25, 120],
    <int>[-25, -45, -5, -5, -5, -5, -45, -25],
    <int>[20, -5, 15, 3, 3, 15, -5, 20],
    <int>[10, -5, 3, 2, 2, 3, -5, 10],
    <int>[10, -5, 3, 2, 2, 3, -5, 10],
    <int>[20, -5, 15, 3, 3, 15, -5, 20],
    <int>[-25, -45, -5, -5, -5, -5, -45, -25],
    <int>[120, -25, 20, 10, 10, 20, -25, 120],
  ];

  bool vsBot;
  late List<List<int?>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  bool lastMoveCausedPass = false;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void _initBoard() {
    board = List<List<int?>>.generate(
      size,
      (_) => List<int?>.filled(size, null),
    );
    board[3][3] = 1;
    board[3][4] = 0;
    board[4][3] = 0;
    board[4][4] = 1;
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastMoveCausedPass = false;
  }

  List<int> discCounts() {
    int p0 = 0;
    int p1 = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == 0) p0++;
        if (board[r][c] == 1) p1++;
      }
    }
    return <int>[p0, p1];
  }

  List<math.Point<int>> flipsForMove(int r, int c, int player) {
    if (r < 0 || r >= size || c < 0 || c >= size || board[r][c] != null) {
      return const <math.Point<int>>[];
    }
    final opponent = 1 - player;
    final totalFlips = <math.Point<int>>[];

    for (final d in _dirs) {
      final line = <math.Point<int>>[];
      int nr = r + d[0];
      int nc = c + d[1];
      while (nr >= 0 &&
          nr < size &&
          nc >= 0 &&
          nc < size &&
          board[nr][nc] == opponent) {
        line.add(math.Point<int>(nr, nc));
        nr += d[0];
        nc += d[1];
      }
      if (line.isNotEmpty &&
          nr >= 0 &&
          nr < size &&
          nc >= 0 &&
          nc < size &&
          board[nr][nc] == player) {
        totalFlips.addAll(line);
      }
    }
    return totalFlips;
  }

  List<math.Point<int>> validMovesFor(int player) {
    final moves = <math.Point<int>>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (flipsForMove(r, c, player).isNotEmpty) {
          moves.add(math.Point<int>(r, c));
        }
      }
    }
    return moves;
  }

  Set<math.Point<int>> get validMoveSet =>
      isFinished ? const <math.Point<int>>{} : validMovesFor(currentPlayer).toSet();

  OthelloMoveResult? playMove(int r, int c) {
    if (isFinished) return null;
    final flips = flipsForMove(r, c, currentPlayer);
    if (flips.isEmpty) return null;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 60) _undoStack.removeAt(0);

    final mover = currentPlayer;
    board[r][c] = mover;
    for (final pt in flips) {
      board[pt.x][pt.y] = mover;
    }
    moveCount++;

    final next = 1 - mover;
    final nextMoves = validMovesFor(next);
    bool opponentPassed = false;
    if (nextMoves.isNotEmpty) {
      currentPlayer = next;
      lastMoveCausedPass = false;
    } else {
      final moverMoves = validMovesFor(mover);
      if (moverMoves.isNotEmpty) {
        currentPlayer = mover;
        opponentPassed = true;
        lastMoveCausedPass = true;
      } else {
        _finishMatch();
      }
    }

    return OthelloMoveResult(
      row: r,
      col: c,
      player: mover,
      flipped: flips,
      opponentPassed: opponentPassed,
    );
  }

  void _finishMatch() {
    isFinished = true;
    final counts = discCounts();
    if (counts[0] > counts[1]) {
      winnerIndex = 0;
    } else if (counts[1] > counts[0]) {
      winnerIndex = 1;
    } else {
      winnerIndex = null;
    }
  }

  bool undo() {
    if (_undoStack.isEmpty || isFinished) return false;
    if (vsBot) {
      // Pop back until it is human's turn (player 0)
      while (_undoStack.isNotEmpty) {
        final snap = _undoStack.removeLast();
        _applyJson(snap);
        if (currentPlayer == 0) return true;
      }
      return true;
    } else {
      _applyJson(_undoStack.removeLast());
      return true;
    }
  }

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    _undoStack.clear();
    _initBoard();
  }

  /// Positional + mobility minimax AI for Othello tailored to [difficulty].
  math.Point<int>? chooseBotMove({
    int depth = 3,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    final moves = validMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    if (difficulty == BotDifficulty.easy) {
      final rng = math.Random();
      return moves[rng.nextInt(moves.length)];
    }

    final effectiveDepth = difficulty == BotDifficulty.superHard ? 4 : 2;
    final bot = currentPlayer;

    int bestScore = -1000000;
    math.Point<int> bestMove = moves.first;

    for (final move in moves) {
      final clone = _cloneBoard();
      final flips = flipsForMove(move.x, move.y, bot);
      board[move.x][move.y] = bot;
      for (final f in flips) {
        board[f.x][f.y] = bot;
      }
      final score =
          _minimax(effectiveDepth - 1, -1000000, 1000000, false, bot);
      board = clone;
      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }
    return bestMove;
  }

  List<List<int?>> _cloneBoard() =>
      board.map((row) => List<int?>.from(row)).toList();

  int _minimax(int depth, int alpha, int beta, bool maximizing, int bot) {
    final human = 1 - bot;
    final player = maximizing ? bot : human;
    final moves = validMovesFor(player);

    if (depth == 0) {
      return _evaluate(bot);
    }

    if (moves.isEmpty) {
      final otherMoves = validMovesFor(1 - player);
      if (otherMoves.isEmpty) {
        final counts = discCounts();
        return (counts[bot] - counts[human]) * 500;
      }
      return _minimax(depth - 1, alpha, beta, !maximizing, bot);
    }

    if (maximizing) {
      int value = -1000000;
      for (final m in moves) {
        final clone = _cloneBoard();
        final flips = flipsForMove(m.x, m.y, bot);
        board[m.x][m.y] = bot;
        for (final f in flips) {
          board[f.x][f.y] = bot;
        }
        value = math.max(value, _minimax(depth - 1, alpha, beta, false, bot));
        board = clone;
        alpha = math.max(alpha, value);
        if (alpha >= beta) break;
      }
      return value;
    } else {
      int value = 1000000;
      for (final m in moves) {
        final clone = _cloneBoard();
        final flips = flipsForMove(m.x, m.y, human);
        board[m.x][m.y] = human;
        for (final f in flips) {
          board[f.x][f.y] = human;
        }
        value = math.min(value, _minimax(depth - 1, alpha, beta, true, bot));
        board = clone;
        beta = math.min(beta, value);
        if (alpha >= beta) break;
      }
      return value;
    }
  }

  int _evaluate(int bot) {
    final human = 1 - bot;
    int positional = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == bot) positional += _weights[r][c];
        if (board[r][c] == human) positional -= _weights[r][c];
      }
    }
    final mobility = validMovesFor(bot).length - validMovesFor(human).length;
    return positional + mobility * 6;
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'vsBot': vsBot,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastMoveCausedPass': lastMoveCausedPass,
        'board': board,
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    lastMoveCausedPass = (json['lastMoveCausedPass'] as bool?) ?? false;

    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == size) {
      for (int r = 0; r < size; r++) {
        final rawRow = rawBoard[r];
        if (rawRow is List && rawRow.length == size) {
          for (int c = 0; c < size; c++) {
            board[r][c] = (rawRow[c] as num?)?.toInt();
          }
        }
      }
    }
  }

  static OthelloEngine fromJson(Map<String, dynamic> json) {
    final engine = OthelloEngine(
      vsBot: (json['vsBot'] as bool?) ?? false,
    );
    engine._applyJson(json);
    final rawUndo = json['undoStack'];
    if (rawUndo is List) {
      for (final item in rawUndo) {
        if (item is Map<String, dynamic>) {
          engine._undoStack.add(item);
        }
      }
    }
    return engine;
  }
}
