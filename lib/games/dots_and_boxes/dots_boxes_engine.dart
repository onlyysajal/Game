import 'dart:math' as math;
import '../../core/models/game_meta.dart';

enum EdgeOrientation { horizontal, vertical }

class DotsEdgeMove {
  const DotsEdgeMove({
    required this.orientation,
    required this.row,
    required this.col,
    required this.player,
    required this.capturedBoxes,
  });

  final EdgeOrientation orientation;
  final int row;
  final int col;
  final int player;
  final List<math.Point<int>> capturedBoxes;
}

/// Pure Dart engine for 2–4 player Dots & Boxes supporting 4×4 or 5×5 box grids.
class DotsBoxesEngine {
  DotsBoxesEngine({
    int boxSize = 4,
    int playerCount = 2,
  })  : _boxSize = boxSize.clamp(3, 6),
        _playerCount = playerCount.clamp(2, 4) {
    _initBoards();
  }

  int _boxSize;
  int _playerCount;
  late List<List<int?>> hEdges; // (boxSize + 1) x boxSize
  late List<List<int?>> vEdges; // boxSize x (boxSize + 1)
  late List<List<int?>> boxes; // boxSize x boxSize
  int currentPlayer = 0;
  int moveCount = 0;
  int lastCapturedCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  int get boxSize => _boxSize;
  int get dotCount => _boxSize + 1;
  int get playerCount => _playerCount;
  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void _initBoards() {
    hEdges = List<List<int?>>.generate(
      _boxSize + 1,
      (_) => List<int?>.filled(_boxSize, null),
    );
    vEdges = List<List<int?>>.generate(
      _boxSize,
      (_) => List<int?>.filled(_boxSize + 1, null),
    );
    boxes = List<List<int?>>.generate(
      _boxSize,
      (_) => List<int?>.filled(_boxSize, null),
    );
    currentPlayer = 0;
    moveCount = 0;
    lastCapturedCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  List<int> scores() {
    final totals = List<int>.filled(_playerCount, 0);
    for (int r = 0; r < _boxSize; r++) {
      for (int c = 0; c < _boxSize; c++) {
        final owner = boxes[r][c];
        if (owner != null && owner >= 0 && owner < _playerCount) {
          totals[owner]++;
        }
      }
    }
    return totals;
  }

  bool isEdgeFree(EdgeOrientation orientation, int r, int c) {
    if (isFinished) return false;
    if (orientation == EdgeOrientation.horizontal) {
      if (r < 0 || r > _boxSize || c < 0 || c >= _boxSize) return false;
      return hEdges[r][c] == null;
    } else {
      if (r < 0 || r >= _boxSize || c < 0 || c > _boxSize) return false;
      return vEdges[r][c] == null;
    }
  }

  DotsEdgeMove? claimEdge(EdgeOrientation orientation, int r, int c) {
    if (!isEdgeFree(orientation, r, c)) return null;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 60) _undoStack.removeAt(0);

    final mover = currentPlayer;
    if (orientation == EdgeOrientation.horizontal) {
      hEdges[r][c] = mover;
    } else {
      vEdges[r][c] = mover;
    }
    moveCount++;

    final captured = <math.Point<int>>[];
    if (orientation == EdgeOrientation.horizontal) {
      if (r > 0 && _isBoxClosed(r - 1, c)) {
        boxes[r - 1][c] = mover;
        captured.add(math.Point<int>(r - 1, c));
      }
      if (r < _boxSize && _isBoxClosed(r, c)) {
        boxes[r][c] = mover;
        captured.add(math.Point<int>(r, c));
      }
    } else {
      if (c > 0 && _isBoxClosed(r, c - 1)) {
        boxes[r][c - 1] = mover;
        captured.add(math.Point<int>(r, c - 1));
      }
      if (c < _boxSize && _isBoxClosed(r, c)) {
        boxes[r][c] = mover;
        captured.add(math.Point<int>(r, c));
      }
    }

    lastCapturedCount = captured.length;
    if (_allBoxesClaimed()) {
      _finishMatch();
    } else if (captured.isEmpty) {
      currentPlayer = (currentPlayer + 1) % _playerCount;
    }

    return DotsEdgeMove(
      orientation: orientation,
      row: r,
      col: c,
      player: mover,
      capturedBoxes: captured,
    );
  }

  bool _isBoxClosed(int r, int c) {
    return hEdges[r][c] != null &&
        hEdges[r + 1][c] != null &&
        vEdges[r][c] != null &&
        vEdges[r][c + 1] != null;
  }

  bool _allBoxesClaimed() {
    for (int r = 0; r < _boxSize; r++) {
      for (int c = 0; c < _boxSize; c++) {
        if (boxes[r][c] == null) return false;
      }
    }
    return true;
  }

  void _finishMatch() {
    isFinished = true;
    final list = scores();
    int bestScore = -1;
    int? bestIdx;
    bool tie = false;
    for (int i = 0; i < list.length; i++) {
      if (list[i] > bestScore) {
        bestScore = list[i];
        bestIdx = i;
        tie = false;
      } else if (list[i] == bestScore) {
        tie = true;
      }
    }
    winnerIndex = tie ? null : bestIdx;
  }

  bool undo() {
    if (_undoStack.isEmpty || isFinished) return false;
    _applyJson(_undoStack.removeLast());
    return true;
  }

  /// Selects an edge for the Bot according to [difficulty].
  ({EdgeOrientation orientation, int row, int col})? chooseBotEdge(
      BotDifficulty difficulty) {
    final freeEdges = <({EdgeOrientation orientation, int row, int col})>[];
    for (int r = 0; r <= _boxSize; r++) {
      for (int c = 0; c < _boxSize; c++) {
        if (hEdges[r][c] == null) {
          freeEdges.add(
              (orientation: EdgeOrientation.horizontal, row: r, col: c));
        }
      }
    }
    for (int r = 0; r < _boxSize; r++) {
      for (int c = 0; c <= _boxSize; c++) {
        if (vEdges[r][c] == null) {
          freeEdges.add(
              (orientation: EdgeOrientation.vertical, row: r, col: c));
        }
      }
    }
    if (freeEdges.isEmpty) return null;

    final rng = math.Random();
    if (difficulty == BotDifficulty.easy) {
      return freeEdges[rng.nextInt(freeEdges.length)];
    }

    final captures = <({EdgeOrientation orientation, int row, int col})>[];
    final safe = <({EdgeOrientation orientation, int row, int col})>[];
    final risky = <({EdgeOrientation orientation, int row, int col, int give})>[];

    for (final edge in freeEdges) {
      final adjacent = _adjacentBoxes(edge.orientation, edge.row, edge.col);
      bool closes = false;
      bool createsThree = false;
      int maxGive = 0;
      for (final b in adjacent) {
        final sides = _boxEdgeCount(b.x, b.y);
        if (sides == 3) closes = true;
        if (sides == 2) {
          createsThree = true;
          maxGive++;
        }
      }
      if (closes) {
        captures.add(edge);
      } else if (!createsThree) {
        safe.add(edge);
      } else {
        risky.add((
          orientation: edge.orientation,
          row: edge.row,
          col: edge.col,
          give: maxGive,
        ));
      }
    }

    if (captures.isNotEmpty) {
      return captures[rng.nextInt(captures.length)];
    }
    if (safe.isNotEmpty) {
      return safe[rng.nextInt(safe.length)];
    }
    if (difficulty == BotDifficulty.superHard && risky.isNotEmpty) {
      // Minimize chain sacrifice by checking smallest chain created
      risky.sort((a, b) => a.give.compareTo(b.give));
      return (
        orientation: risky.first.orientation,
        row: risky.first.row,
        col: risky.first.col,
      );
    }
    return freeEdges[rng.nextInt(freeEdges.length)];
  }

  List<math.Point<int>> _adjacentBoxes(
      EdgeOrientation orientation, int r, int c) {
    final res = <math.Point<int>>[];
    if (orientation == EdgeOrientation.horizontal) {
      if (r > 0) res.add(math.Point<int>(r - 1, c));
      if (r < _boxSize) res.add(math.Point<int>(r, c));
    } else {
      if (c > 0) res.add(math.Point<int>(r, c - 1));
      if (c < _boxSize) res.add(math.Point<int>(r, c));
    }
    return res;
  }

  int _boxEdgeCount(int r, int c) {
    int count = 0;
    if (hEdges[r][c] != null) count++;
    if (hEdges[r + 1][c] != null) count++;
    if (vEdges[r][c] != null) count++;
    if (vEdges[r][c + 1] != null) count++;
    return count;
  }

  void reset({int? playerCount, int? boxSize}) {
    if (playerCount != null) _playerCount = playerCount.clamp(2, 4);
    if (boxSize != null) _boxSize = boxSize.clamp(3, 6);
    _undoStack.clear();
    _initBoards();
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'boxSize': _boxSize,
        'playerCount': _playerCount,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'lastCapturedCount': lastCapturedCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'hEdges': hEdges,
        'vEdges': vEdges,
        'boxes': boxes,
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    final nextBoxSize = ((json['boxSize'] as num?) ?? _boxSize).toInt();
    final nextPlayerCount =
        ((json['playerCount'] as num?) ?? _playerCount).toInt();
    if (nextBoxSize != _boxSize || nextPlayerCount != _playerCount) {
      _boxSize = nextBoxSize.clamp(3, 6);
      _playerCount = nextPlayerCount.clamp(2, 4);
      _initBoards();
    }

    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    lastCapturedCount = ((json['lastCapturedCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    _decodeGrid(json['hEdges'], hEdges);
    _decodeGrid(json['vEdges'], vEdges);
    _decodeGrid(json['boxes'], boxes);
  }

  void _decodeGrid(Object? raw, List<List<int?>> target) {
    if (raw is! List || raw.length != target.length) return;
    for (int r = 0; r < target.length; r++) {
      final row = raw[r];
      if (row is List && row.length == target[r].length) {
        for (int c = 0; c < target[r].length; c++) {
          target[r][c] = (row[c] as num?)?.toInt();
        }
      }
    }
  }

  static DotsBoxesEngine fromJson(Map<String, dynamic> json) {
    final engine = DotsBoxesEngine(
      boxSize: ((json['boxSize'] as num?) ?? 4).toInt(),
      playerCount: ((json['playerCount'] as num?) ?? 2).toInt(),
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
