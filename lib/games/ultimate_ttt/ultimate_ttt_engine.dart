import 'dart:math' as math;
import '../../core/models/game_meta.dart';

/// Pure Dart engine for Ultimate Tic-Tac-Toe (9 linked 3×3 mini-boards).
class UltimateTttEngine {
  UltimateTttEngine({this.vsBot = false}) {
    _init();
  }

  static const List<List<int>> _winLines = <List<int>>[
    <int>[0, 1, 2],
    <int>[3, 4, 5],
    <int>[6, 7, 8],
    <int>[0, 3, 6],
    <int>[1, 4, 7],
    <int>[2, 5, 8],
    <int>[0, 4, 8],
    <int>[2, 4, 6],
  ];

  bool vsBot;
  late List<List<int?>> cells; // 9 boards x 9 cells
  late List<int?> miniWinners; // null=open, 0/1=player, -1=draw
  int? activeBoard; // null = free choice across open mini-boards
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  List<int> winningMacroLine = <int>[];
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void _init() {
    cells = List<List<int?>>.generate(9, (_) => List<int?>.filled(9, null));
    miniWinners = List<int?>.filled(9, null);
    activeBoard = null;
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    winningMacroLine = <int>[];
  }

  List<int> miniBoardScores() {
    int p0 = 0;
    int p1 = 0;
    for (final w in miniWinners) {
      if (w == 0) p0++;
      if (w == 1) p1++;
    }
    return <int>[p0, p1];
  }

  bool isMiniBoardPlayable(int boardIdx) {
    if (isFinished || miniWinners[boardIdx] != null) return false;
    return activeBoard == null || activeBoard == boardIdx;
  }

  bool canPlay(int boardIdx, int cellIdx) {
    if (boardIdx < 0 || boardIdx >= 9 || cellIdx < 0 || cellIdx >= 9) {
      return false;
    }
    if (!isMiniBoardPlayable(boardIdx)) return false;
    return cells[boardIdx][cellIdx] == null;
  }

  bool playMove(int boardIdx, int cellIdx) {
    if (!canPlay(boardIdx, cellIdx)) return false;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 81) _undoStack.removeAt(0);

    final mover = currentPlayer;
    cells[boardIdx][cellIdx] = mover;
    moveCount++;

    final localWin = _check3x3Winner(cells[boardIdx]);
    if (localWin != null) {
      miniWinners[boardIdx] = localWin;
    } else if (cells[boardIdx].every((c) => c != null)) {
      miniWinners[boardIdx] = -1; // mini-board draw
    }

    final macroLine = _findMacroWinLine(mover);
    if (macroLine.isNotEmpty) {
      isFinished = true;
      winnerIndex = mover;
      winningMacroLine = macroLine;
      activeBoard = null;
    } else if (miniWinners.every((w) => w != null)) {
      isFinished = true;
      winnerIndex = null;
      activeBoard = null;
    } else {
      activeBoard = miniWinners[cellIdx] == null ? cellIdx : null;
      currentPlayer = 1 - mover;
    }
    return true;
  }

  int? _check3x3Winner(List<int?> board) {
    for (final line in _winLines) {
      final a = board[line[0]];
      if (a != null && a >= 0 && a == board[line[1]] && a == board[line[2]]) {
        return a;
      }
    }
    return null;
  }

  List<int> _findMacroWinLine(int player) {
    for (final line in _winLines) {
      if (miniWinners[line[0]] == player &&
          miniWinners[line[1]] == player &&
          miniWinners[line[2]] == player) {
        return line;
      }
    }
    return const <int>[];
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

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    _undoStack.clear();
    _init();
  }

  /// Tactical heuristic AI for Ultimate Tic-Tac-Toe tailored to [difficulty].
  math.Point<int>? chooseBotMove({BotDifficulty difficulty = BotDifficulty.hard}) {
    if (isFinished) return null;
    final legalMoves = <math.Point<int>>[];
    for (int b = 0; b < 9; b++) {
      if (!isMiniBoardPlayable(b)) continue;
      for (int c = 0; c < 9; c++) {
        if (cells[b][c] == null) {
          legalMoves.add(math.Point<int>(b, c));
        }
      }
    }
    if (legalMoves.isEmpty) return null;
    final rng = math.Random();
    if (difficulty == BotDifficulty.easy) {
      return legalMoves[rng.nextInt(legalMoves.length)];
    }

    final bot = currentPlayer;
    final human = 1 - bot;

    int bestScore = -1000000;
    math.Point<int> bestMove = legalMoves.first;

    for (final m in legalMoves) {
      int score = 0;
      final b = m.x;
      final c = m.y;

      cells[b][c] = bot;
      final winsMini = _check3x3Winner(cells[b]) == bot;
      final prevMini = miniWinners[b];
      if (winsMini) miniWinners[b] = bot;

      if (_findMacroWinLine(bot).isNotEmpty) {
        score += 100000;
      }
      if (winsMini) {
        score += 65;
        if (b == 4) score += 20;
        if (b == 0 || b == 2 || b == 6 || b == 8) score += 10;
      }

      cells[b][c] = human;
      if (_check3x3Winner(cells[b]) == human) {
        score += 42;
      }
      cells[b][c] = bot;

      if (c == 4) score += 6;

      if (miniWinners[c] != null) {
        score -= difficulty == BotDifficulty.superHard ? 80 : 48;
      } else {
        for (int oc = 0; oc < 9; oc++) {
          if (cells[c][oc] == null) {
            cells[c][oc] = human;
            final oppWinsTarget = _check3x3Winner(cells[c]) == human;
            if (oppWinsTarget && difficulty == BotDifficulty.superHard) {
              miniWinners[c] = human;
              if (_findMacroWinLine(human).isNotEmpty) {
                score -= 50000;
              }
              miniWinners[c] = null;
            }
            cells[c][oc] = null;
            if (oppWinsTarget) {
              score -= 36;
              break;
            }
          }
        }
      }

      cells[b][c] = null;
      miniWinners[b] = prevMini;

      if (score > bestScore) {
        bestScore = score;
        bestMove = m;
      }
    }
    return bestMove;
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'vsBot': vsBot,
        'activeBoard': activeBoard,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'winningMacroLine': winningMacroLine,
        'miniWinners': miniWinners,
        'cells': cells,
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    activeBoard = (json['activeBoard'] as num?)?.toInt();
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    final rawLine = json['winningMacroLine'];
    if (rawLine is List) {
      winningMacroLine = rawLine.map((e) => (e as num).toInt()).toList();
    }

    final rawMini = json['miniWinners'];
    if (rawMini is List && rawMini.length == 9) {
      for (int i = 0; i < 9; i++) {
        miniWinners[i] = (rawMini[i] as num?)?.toInt();
      }
    }

    final rawCells = json['cells'];
    if (rawCells is List && rawCells.length == 9) {
      for (int b = 0; b < 9; b++) {
        final row = rawCells[b];
        if (row is List && row.length == 9) {
          for (int c = 0; c < 9; c++) {
            cells[b][c] = (row[c] as num?)?.toInt();
          }
        }
      }
    }
  }

  static UltimateTttEngine fromJson(Map<String, dynamic> json) {
    final engine = UltimateTttEngine(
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
