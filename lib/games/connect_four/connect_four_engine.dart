import 'dart:math' as math;
import '../../core/models/game_meta.dart';

/// Pure Dart engine for Neon Connect Four (7×6) with Alpha-Beta tactical AI.
class ConnectFourEngine {
  ConnectFourEngine({
    this.rows = 6,
    this.cols = 7,
    this.vsBot = false,
  }) : board = List<List<int?>>.generate(
          rows,
          (_) => List<int?>.filled(cols, null),
        );

  final int rows;
  final int cols;
  bool vsBot;
  List<List<int?>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  List<math.Point<int>> winningCells = <math.Point<int>>[];
  List<int> roundWins = <int>[0, 0];
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  bool canDrop(int col) {
    if (isFinished || col < 0 || col >= cols) return false;
    return board[0][col] == null;
  }

  int? landingRow(int col) {
    if (col < 0 || col >= cols) return null;
    for (int r = rows - 1; r >= 0; r--) {
      if (board[r][col] == null) return r;
    }
    return null;
  }

  /// Drops current player's disc into [col] and returns the landed row, or null if invalid.
  int? dropDisc(int col) {
    final targetRow = landingRow(col);
    if (targetRow == null || isFinished) return null;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 42) _undoStack.removeAt(0);

    board[targetRow][col] = currentPlayer;
    moveCount++;

    final winLine = _findWinLine(targetRow, col, currentPlayer);
    if (winLine.isNotEmpty) {
      isFinished = true;
      winnerIndex = currentPlayer;
      winningCells = winLine;
      roundWins[currentPlayer]++;
    } else if (moveCount >= rows * cols) {
      isFinished = true;
      winnerIndex = null;
      winningCells = const <math.Point<int>>[];
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return targetRow;
  }

  bool undo() {
    if (_undoStack.isEmpty || isFinished) return false;
    final steps = vsBot && _undoStack.length >= 2 ? 2 : 1;
    Map<String, dynamic>? snap;
    for (int i = 0; i < steps && _undoStack.isNotEmpty; i++) {
      snap = _undoStack.removeLast();
    }
    if (snap != null) {
      _applyJson(snap);
      return true;
    }
    return false;
  }

  void resetRound({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int?>>.generate(
      rows,
      (_) => List<int?>.filled(cols, null),
    );
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    winningCells = <math.Point<int>>[];
    _undoStack.clear();
  }

  List<math.Point<int>> _findWinLine(int r, int c, int player) {
    const dirs = <List<int>>[
      <int>[0, 1],
      <int>[1, 0],
      <int>[1, 1],
      <int>[1, -1],
    ];

    for (final d in dirs) {
      final line = <math.Point<int>>[math.Point<int>(r, c)];
      for (final sign in <int>[-1, 1]) {
        int nr = r + d[0] * sign;
        int nc = c + d[1] * sign;
        while (nr >= 0 &&
            nr < rows &&
            nc >= 0 &&
            nc < cols &&
            board[nr][nc] == player) {
          if (sign == -1) {
            line.insert(0, math.Point<int>(nr, nc));
          } else {
            line.add(math.Point<int>(nr, nc));
          }
          nr += d[0] * sign;
          nc += d[1] * sign;
        }
      }
      if (line.length >= 4) return line;
    }
    return const <math.Point<int>>[];
  }

  /// Alpha-Beta pruning bot selecting a column tailored to [difficulty].
  int chooseBotColumn({
    int depth = 5,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    final validCols = _orderedValidCols();
    if (validCols.isEmpty) return 0;

    final rng = math.Random();
    final bot = currentPlayer;
    final human = 1 - bot;

    if (difficulty == BotDifficulty.easy) {
      // Easy: takes obvious wins 55% of the time, otherwise casual move
      if (rng.nextDouble() < 0.55) {
        for (final col in validCols) {
          final row = landingRow(col)!;
          board[row][col] = bot;
          final wins = _findWinLine(row, col, bot).isNotEmpty;
          board[row][col] = null;
          if (wins) return col;
        }
      }
      return validCols[rng.nextInt(validCols.length)];
    }

    final effectiveDepth = difficulty == BotDifficulty.superHard ? 6 : 3;

    // Immediate winning move
    for (final col in validCols) {
      final row = landingRow(col)!;
      board[row][col] = bot;
      final wins = _findWinLine(row, col, bot).isNotEmpty;
      board[row][col] = null;
      if (wins) return col;
    }

    // Immediate block
    for (final col in validCols) {
      final row = landingRow(col)!;
      board[row][col] = human;
      final humanWins = _findWinLine(row, col, human).isNotEmpty;
      board[row][col] = null;
      if (humanWins) return col;
    }

    int bestScore = -1000000;
    int bestCol = validCols.first;
    for (final col in validCols) {
      final row = landingRow(col)!;
      board[row][col] = bot;
      final score =
          _minimax(effectiveDepth - 1, -1000000, 1000000, false, bot);
      board[row][col] = null;
      if (score > bestScore) {
        bestScore = score;
        bestCol = col;
      }
    }
    return bestCol;
  }

  List<int> _orderedValidCols() {
    const order = <int>[3, 2, 4, 1, 5, 0, 6];
    return order.where((c) => c < cols && board[0][c] == null).toList();
  }

  int _minimax(int depth, int alpha, int beta, bool maximizing, int bot) {
    final human = 1 - bot;
    final valid = _orderedValidCols();
    if (depth == 0 || valid.isEmpty) {
      return _evaluateBoard(bot);
    }

    if (maximizing) {
      int value = -1000000;
      for (final col in valid) {
        final row = landingRow(col)!;
        board[row][col] = bot;
        if (_findWinLine(row, col, bot).isNotEmpty) {
          board[row][col] = null;
          return 100000 + depth;
        }
        value = math.max(value, _minimax(depth - 1, alpha, beta, false, bot));
        board[row][col] = null;
        alpha = math.max(alpha, value);
        if (alpha >= beta) break;
      }
      return value;
    } else {
      int value = 1000000;
      for (final col in valid) {
        final row = landingRow(col)!;
        board[row][col] = human;
        if (_findWinLine(row, col, human).isNotEmpty) {
          board[row][col] = null;
          return -100000 - depth;
        }
        value = math.min(value, _minimax(depth - 1, alpha, beta, true, bot));
        board[row][col] = null;
        beta = math.min(beta, value);
        if (alpha >= beta) break;
      }
      return value;
    }
  }

  int _evaluateBoard(int bot) {
    int score = 0;
    final centerCol = cols ~/ 2;
    for (int r = 0; r < rows; r++) {
      if (board[r][centerCol] == bot) score += 4;
    }

    // Horizontal, vertical, and diagonal 4-cell windows
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if (c + 3 < cols) {
          score += _scoreWindow(
              <int?>[board[r][c], board[r][c + 1], board[r][c + 2], board[r][c + 3]],
              bot);
        }
        if (r + 3 < rows) {
          score += _scoreWindow(
              <int?>[board[r][c], board[r + 1][c], board[r + 2][c], board[r + 3][c]],
              bot);
        }
        if (r + 3 < rows && c + 3 < cols) {
          score += _scoreWindow(<int?>[
            board[r][c],
            board[r + 1][c + 1],
            board[r + 2][c + 2],
            board[r + 3][c + 3]
          ], bot);
        }
        if (r + 3 < rows && c - 3 >= 0) {
          score += _scoreWindow(<int?>[
            board[r][c],
            board[r + 1][c - 1],
            board[r + 2][c - 2],
            board[r + 3][c - 3]
          ], bot);
        }
      }
    }
    return score;
  }

  int _scoreWindow(List<int?> window, int bot) {
    final human = 1 - bot;
    int botCount = 0;
    int humanCount = 0;
    int empty = 0;
    for (final cell in window) {
      if (cell == bot) {
        botCount++;
      } else if (cell == human) {
        humanCount++;
      } else {
        empty++;
      }
    }
    if (botCount == 4) return 1000;
    if (humanCount == 4) return -1000;
    if (botCount == 3 && empty == 1) return 14;
    if (botCount == 2 && empty == 2) return 3;
    if (humanCount == 3 && empty == 1) return -16;
    if (humanCount == 2 && empty == 2) return -2;
    return 0;
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'rows': rows,
        'cols': cols,
        'vsBot': vsBot,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'roundWins': roundWins,
        'winningCells': winningCells
            .map((p) => <int>[p.x, p.y])
            .toList(),
        'board': board,
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    final rawWins = json['roundWins'];
    if (rawWins is List && rawWins.length == 2) {
      roundWins = rawWins.map((e) => (e as num).toInt()).toList();
    }

    final rawWinCells = json['winningCells'];
    if (rawWinCells is List) {
      winningCells = rawWinCells
          .whereType<List<dynamic>>()
          .where((p) => p.length == 2)
          .map((p) => math.Point<int>(
                (p[0] as num).toInt(),
                (p[1] as num).toInt(),
              ))
          .toList();
    }

    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == rows) {
      for (int r = 0; r < rows; r++) {
        final rawRow = rawBoard[r];
        if (rawRow is List && rawRow.length == cols) {
          for (int c = 0; c < cols; c++) {
            board[r][c] = (rawRow[c] as num?)?.toInt();
          }
        }
      }
    }
  }

  static ConnectFourEngine fromJson(Map<String, dynamic> json) {
    final engine = ConnectFourEngine(
      rows: ((json['rows'] as num?) ?? 6).toInt(),
      cols: ((json['cols'] as num?) ?? 7).toInt(),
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
