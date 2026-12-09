import 'dart:math' as math;
import '../../core/models/game_meta.dart';

class CheckerPiece {
  const CheckerPiece({required this.owner, this.isKing = false});

  final int owner;
  final bool isKing;

  CheckerPiece copyWith({int? owner, bool? isKing}) => CheckerPiece(
        owner: owner ?? this.owner,
        isKing: isKing ?? this.isKing,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'owner': owner,
        'isKing': isKing,
      };

  static CheckerPiece fromJson(Map<String, dynamic> json) => CheckerPiece(
        owner: ((json['owner'] as num?) ?? 0).toInt(),
        isKing: (json['isKing'] as bool?) ?? false,
      );
}

class CheckerMove {
  const CheckerMove({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
    this.capturedRow,
    this.capturedCol,
  });

  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  final int? capturedRow;
  final int? capturedCol;

  bool get isJump => capturedRow != null && capturedCol != null;
}

/// Pure Dart engine for 8×8 Checkers (Draughts) with multi-jump chains and AI.
class CheckersEngine {
  CheckersEngine({this.vsBot = false}) {
    _initBoard();
  }

  static const int size = 8;

  bool vsBot;
  late List<List<CheckerPiece?>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  math.Point<int>? lockedJumpPiece;
  bool isFinished = false;
  int? winnerIndex;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void _initBoard() {
    board = List<List<CheckerPiece?>>.generate(
      size,
      (_) => List<CheckerPiece?>.filled(size, null),
    );
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if ((r + c).isOdd) {
          if (r < 3) {
            board[r][c] = const CheckerPiece(owner: 1);
          } else if (r > 4) {
            board[r][c] = const CheckerPiece(owner: 0);
          }
        }
      }
    }
    currentPlayer = 0;
    moveCount = 0;
    lockedJumpPiece = null;
    isFinished = false;
    winnerIndex = null;
  }

  List<int> pieceCounts() {
    int p0 = 0;
    int p1 = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final piece = board[r][c];
        if (piece?.owner == 0) p0++;
        if (piece?.owner == 1) p1++;
      }
    }
    return <int>[p0, p1];
  }

  List<CheckerMove> legalMovesFor(int player) {
    if (isFinished) return const <CheckerMove>[];

    if (lockedJumpPiece != null) {
      return _jumpsForPiece(lockedJumpPiece!.x, lockedJumpPiece!.y, player);
    }

    final jumps = <CheckerMove>[];
    final steps = <CheckerMove>[];

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final piece = board[r][c];
        if (piece == null || piece.owner != player) continue;
        jumps.addAll(_jumpsForPiece(r, c, player));
        if (jumps.isEmpty) {
          steps.addAll(_stepsForPiece(r, c, piece));
        }
      }
    }
    return jumps.isNotEmpty ? jumps : steps;
  }

  List<CheckerMove> legalMovesForPiece(int r, int c) {
    return legalMovesFor(currentPlayer)
        .where((m) => m.fromRow == r && m.fromCol == c)
        .toList();
  }

  List<int> _rowDirsFor(CheckerPiece piece) {
    if (piece.isKing) return const <int>[-1, 1];
    return piece.owner == 0 ? const <int>[-1] : const <int>[1];
  }

  List<CheckerMove> _stepsForPiece(int r, int c, CheckerPiece piece) {
    final moves = <CheckerMove>[];
    for (final dr in _rowDirsFor(piece)) {
      for (final dc in const <int>[-1, 1]) {
        final nr = r + dr;
        final nc = c + dc;
        if (_inBounds(nr, nc) && board[nr][nc] == null) {
          moves.add(
            CheckerMove(fromRow: r, fromCol: c, toRow: nr, toCol: nc),
          );
        }
      }
    }
    return moves;
  }

  List<CheckerMove> _jumpsForPiece(int r, int c, int player) {
    final piece = board[r][c];
    if (piece == null || piece.owner != player) return const <CheckerMove>[];
    final moves = <CheckerMove>[];
    final opponent = 1 - player;

    for (final dr in _rowDirsFor(piece)) {
      for (final dc in const <int>[-1, 1]) {
        final midR = r + dr;
        final midC = c + dc;
        final dstR = r + dr * 2;
        final dstC = c + dc * 2;
        if (_inBounds(dstR, dstC) &&
            board[dstR][dstC] == null &&
            board[midR][midC]?.owner == opponent) {
          moves.add(
            CheckerMove(
              fromRow: r,
              fromCol: c,
              toRow: dstR,
              toCol: dstC,
              capturedRow: midR,
              capturedCol: midC,
            ),
          );
        }
      }
    }
    return moves;
  }

  bool _inBounds(int r, int c) => r >= 0 && r < size && c >= 0 && c < size;

  /// Applies a move and returns whether it was accepted.
  bool applyMove(CheckerMove move) {
    if (isFinished) return false;
    final legal = legalMovesFor(currentPlayer);
    final match = legal.where((m) =>
        m.fromRow == move.fromRow &&
        m.fromCol == move.fromCol &&
        m.toRow == move.toRow &&
        m.toCol == move.toCol);
    if (match.isEmpty) return false;
    final actual = match.first;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 80) _undoStack.removeAt(0);

    final mover = currentPlayer;
    var piece = board[actual.fromRow][actual.fromCol]!;
    board[actual.fromRow][actual.fromCol] = null;

    if (actual.isJump) {
      board[actual.capturedRow!][actual.capturedCol!] = null;
    }

    final reachedBackRow =
        (mover == 0 && actual.toRow == 0) || (mover == 1 && actual.toRow == 7);
    final promotedNow = !piece.isKing && reachedBackRow;
    if (promotedNow) {
      piece = piece.copyWith(isKing: true);
    }

    board[actual.toRow][actual.toCol] = piece;
    moveCount++;

    // Multi-jump continues if piece jumped, wasn't just promoted, and has further jumps
    if (actual.isJump && !promotedNow) {
      final followUpJumps =
          _jumpsForPiece(actual.toRow, actual.toCol, mover);
      if (followUpJumps.isNotEmpty) {
        lockedJumpPiece = math.Point<int>(actual.toRow, actual.toCol);
        return true;
      }
    }

    lockedJumpPiece = null;
    final nextPlayer = 1 - mover;
    final nextMoves = legalMovesFor(nextPlayer);
    if (nextMoves.isEmpty) {
      isFinished = true;
      winnerIndex = mover;
    } else {
      currentPlayer = nextPlayer;
    }
    return true;
  }

  bool undo() {
    if (_undoStack.isEmpty || isFinished) return false;
    if (vsBot) {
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

  /// Alpha-Beta pruning tactical bot for Checkers tailored to [difficulty].
  CheckerMove? chooseBotMove({
    int depth = 4,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    final moves = legalMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    if (moves.length == 1) return moves.first;
    if (difficulty == BotDifficulty.easy) {
      return moves[math.Random().nextInt(moves.length)];
    }

    final effectiveDepth = difficulty == BotDifficulty.superHard ? 5 : 3;
    int bestScore = -1000000;
    CheckerMove bestMove = moves.first;

    for (final move in moves) {
      final snap = toJson(includeUndo: false);
      applyMove(move);
      final score = _minimax(
        effectiveDepth - 1,
        -1000000,
        1000000,
        currentPlayer == 1,
      );
      _applyJson(snap);

      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }
    return bestMove;
  }

  int _minimax(int depth, int alpha, int beta, bool maximizing) {
    if (isFinished) {
      return winnerIndex == 1 ? 100000 + depth : -100000 - depth;
    }
    if (depth <= 0) {
      return _evaluateBoard();
    }

    final player = maximizing ? 1 : 0;
    final moves = legalMovesFor(player);
    if (moves.isEmpty) {
      return maximizing ? -100000 - depth : 100000 + depth;
    }

    if (maximizing) {
      int best = -1000000;
      for (final m in moves) {
        final snap = toJson(includeUndo: false);
        applyMove(m);
        best = math.max(
          best,
          _minimax(depth - 1, alpha, beta, currentPlayer == 1),
        );
        _applyJson(snap);
        alpha = math.max(alpha, best);
        if (alpha >= beta) break;
      }
      return best;
    } else {
      int best = 1000000;
      for (final m in moves) {
        final snap = toJson(includeUndo: false);
        applyMove(m);
        best = math.min(
          best,
          _minimax(depth - 1, alpha, beta, currentPlayer == 1),
        );
        _applyJson(snap);
        beta = math.min(beta, best);
        if (alpha >= beta) break;
      }
      return best;
    }
  }

  int _evaluateBoard() {
    int score = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final p = board[r][c];
        if (p == null) continue;
        final base = p.isKing ? 18 : 10;
        final centerBonus = (c >= 2 && c <= 5) ? 2 : 0;
        final advance = p.owner == 1 ? r : (7 - r);
        final val = base + centerBonus + (p.isKing ? 0 : advance);
        if (p.owner == 1) {
          score += val;
        } else {
          score -= val;
        }
      }
    }
    return score;
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'vsBot': vsBot,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'lockedJumpPiece': lockedJumpPiece == null
            ? null
            : <int>[lockedJumpPiece!.x, lockedJumpPiece!.y],
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'board': board
            .map((row) => row.map((p) => p?.toJson()).toList())
            .toList(),
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    final rawLocked = json['lockedJumpPiece'];
    if (rawLocked is List && rawLocked.length == 2) {
      lockedJumpPiece = math.Point<int>(
        (rawLocked[0] as num).toInt(),
        (rawLocked[1] as num).toInt(),
      );
    } else {
      lockedJumpPiece = null;
    }

    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == size) {
      for (int r = 0; r < size; r++) {
        final rawRow = rawBoard[r];
        if (rawRow is List && rawRow.length == size) {
          for (int c = 0; c < size; c++) {
            final cell = rawRow[c];
            board[r][c] = cell is Map<String, dynamic>
                ? CheckerPiece.fromJson(cell)
                : null;
          }
        }
      }
    }
  }

  static CheckersEngine fromJson(Map<String, dynamic> json) {
    final engine = CheckersEngine(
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
