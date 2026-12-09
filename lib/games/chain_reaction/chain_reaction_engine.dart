import 'dart:math' as math;
import '../../core/models/game_meta.dart';

/// Represents a single cell on the Chain Reaction board.
class OrbCell {
  const OrbCell({this.owner, this.count = 0});

  final int? owner;
  final int count;

  OrbCell copyWith({int? owner, int? count, bool clearOwner = false}) {
    return OrbCell(
      owner: clearOwner ? null : (owner ?? this.owner),
      count: count ?? this.count,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'owner': owner,
        'count': count,
      };

  static OrbCell fromJson(Map<String, dynamic> json) => OrbCell(
        owner: (json['owner'] as num?)?.toInt(),
        count: ((json['count'] as num?) ?? 0).toInt(),
      );
}

/// One flying orb transfer used to animate chain reaction waves.
class OrbTransfer {
  const OrbTransfer({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
    required this.player,
  });

  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  final int player;
}

/// Snapshot of a single animation wave during an explosion cascade.
class ExplosionWave {
  const ExplosionWave({
    required this.sources,
    required this.transfers,
  });

  final List<math.Point<int>> sources;
  final List<OrbTransfer> transfers;
}

/// Pure Dart engine for 2–4 player Chain Reaction with wave-by-wave explosion support.
class ChainReactionEngine {
  ChainReactionEngine({
    this.rows = 8,
    this.cols = 6,
    int playerCount = 2,
  })  : _playerCount = playerCount.clamp(2, 4),
        grid = List<List<OrbCell>>.generate(
          rows,
          (_) => List<OrbCell>.generate(cols, (_) => const OrbCell()),
        );

  final int rows;
  final int cols;
  int _playerCount;
  List<List<OrbCell>> grid;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  int get playerCount => _playerCount;
  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  /// Picks a move for AI based on [difficulty].
  math.Point<int>? chooseBotCell(BotDifficulty difficulty) {
    final valid = <math.Point<int>>[];
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if (canPlace(r, c)) valid.add(math.Point<int>(r, c));
      }
    }
    if (valid.isEmpty) return null;
    final rng = math.Random();
    if (difficulty == BotDifficulty.easy) {
      return valid[rng.nextInt(valid.length)];
    }

    int bestScore = -1000000;
    math.Point<int> bestCell = valid.first;

    for (final pt in valid) {
      final r = pt.x;
      final c = pt.y;
      final cell = grid[r][c];
      final mass = criticalMass(r, c);
      int score = 0;

      // Corners & edges explode faster and are easier to hold
      if (mass == 2) score += 16;
      if (mass == 3) score += 8;

      // Prefer cells closer to critical mass or capturing adjacent enemies
      if (cell.count + 1 >= mass) {
        score += 24;
        for (final n in neighbors(r, c)) {
          final nc = grid[n.x][n.y];
          if (nc.owner != null && nc.owner != currentPlayer) {
            score += 20 + nc.count * 6;
          }
        }
      } else {
        score += cell.count * 6;
        if (difficulty == BotDifficulty.superHard) {
          // Avoid building next to an enemy critical-mass bomb unless exploding now
          for (final n in neighbors(r, c)) {
            final nc = grid[n.x][n.y];
            if (nc.owner != null &&
                nc.owner != currentPlayer &&
                nc.count >= criticalMass(n.x, n.y) - 1) {
              score -= 22;
            }
          }
        }
      }
      score += rng.nextInt(4);
      if (score > bestScore) {
        bestScore = score;
        bestCell = pt;
      }
    }
    return bestCell;
  }

  int criticalMass(int r, int c) {
    int mass = 4;
    if (r == 0 || r == rows - 1) mass--;
    if (c == 0 || c == cols - 1) mass--;
    return mass;
  }

  List<math.Point<int>> neighbors(int r, int c) {
    final list = <math.Point<int>>[];
    if (r > 0) list.add(math.Point<int>(r - 1, c));
    if (r < rows - 1) list.add(math.Point<int>(r + 1, c));
    if (c > 0) list.add(math.Point<int>(r, c - 1));
    if (c < cols - 1) list.add(math.Point<int>(r, c + 1));
    return list;
  }

  bool canPlace(int r, int c) {
    if (isFinished) return false;
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    final cell = grid[r][c];
    return cell.owner == null || cell.owner == currentPlayer;
  }

  /// Counts total orbs owned by each player.
  List<int> playerOrbCounts() {
    final counts = List<int>.filled(_playerCount, 0);
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final owner = grid[r][c].owner;
        if (owner != null && owner >= 0 && owner < _playerCount) {
          counts[owner] += grid[r][c].count;
        }
      }
    }
    return counts;
  }

  Set<int> eliminatedPlayers() {
    if (moveCount < _playerCount) return const <int>{};
    final counts = playerOrbCounts();
    final eliminated = <int>{};
    for (int i = 0; i < _playerCount; i++) {
      if (counts[i] == 0) eliminated.add(i);
    }
    return eliminated;
  }

  /// Places an orb at (r, c) and returns the initial wave of critical explosions (if any).
  /// Call [applyExplosionWave] repeatedly while waves are non-empty to animate cascades.
  ExplosionWave? placeOrb(int r, int c) {
    if (!canPlace(r, c)) return null;
    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 20) _undoStack.removeAt(0);

    final cell = grid[r][c];
    grid[r][c] = OrbCell(owner: currentPlayer, count: cell.count + 1);
    moveCount++;

    final firstWave = _collectOverloadedWave(currentPlayer);
    if (firstWave == null) {
      _advanceTurn();
    }
    return firstWave;
  }

  /// Resolves [wave] onto neighbor cells and returns the next triggered wave if any.
  ExplosionWave? stepExplosionWave(ExplosionWave wave) {
    final explodingPlayer = wave.transfers.isNotEmpty
        ? wave.transfers.first.player
        : currentPlayer;

    for (final src in wave.sources) {
      final cell = grid[src.x][src.y];
      final mass = criticalMass(src.x, src.y);
      final remaining = cell.count - mass;
      if (remaining <= 0) {
        grid[src.x][src.y] = const OrbCell();
      } else {
        grid[src.x][src.y] = OrbCell(owner: explodingPlayer, count: remaining);
      }
    }

    for (final transfer in wave.transfers) {
      final dest = grid[transfer.toRow][transfer.toCol];
      grid[transfer.toRow][transfer.toCol] = OrbCell(
        owner: transfer.player,
        count: dest.count + 1,
      );
    }

    // Check victory immediately after each wave so infinite cascades halt cleanly.
    if (_checkVictory()) {
      return null;
    }

    final nextWave = _collectOverloadedWave(explodingPlayer);
    if (nextWave == null) {
      _advanceTurn();
    }
    return nextWave;
  }

  /// Synchronous full resolution helper (useful for tests or instant resolution).
  void placeAndResolveAll(int r, int c) {
    var wave = placeOrb(r, c);
    int safety = 0;
    while (wave != null && safety < 250) {
      wave = stepExplosionWave(wave);
      safety++;
    }
  }

  ExplosionWave? _collectOverloadedWave(int player) {
    final sources = <math.Point<int>>[];
    final transfers = <OrbTransfer>[];

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final cell = grid[r][c];
        if (cell.count >= criticalMass(r, c)) {
          sources.add(math.Point<int>(r, c));
          final owner = cell.owner ?? player;
          for (final n in neighbors(r, c)) {
            transfers.add(
              OrbTransfer(
                fromRow: r,
                fromCol: c,
                toRow: n.x,
                toCol: n.y,
                player: owner,
              ),
            );
          }
        }
      }
    }

    if (sources.isEmpty) return null;
    return ExplosionWave(sources: sources, transfers: transfers);
  }

  bool _checkVictory() {
    if (moveCount < _playerCount) return false;
    final counts = playerOrbCounts();
    final alive = <int>[];
    for (int i = 0; i < _playerCount; i++) {
      if (counts[i] > 0) alive.add(i);
    }
    if (alive.length == 1) {
      isFinished = true;
      winnerIndex = alive.first;
      return true;
    }
    return false;
  }

  void _advanceTurn() {
    if (_checkVictory()) return;
    final eliminated = eliminatedPlayers();
    for (int step = 1; step <= _playerCount; step++) {
      final candidate = (currentPlayer + step) % _playerCount;
      if (!eliminated.contains(candidate)) {
        currentPlayer = candidate;
        return;
      }
    }
  }

  bool undo() {
    if (_undoStack.isEmpty || isFinished) return false;
    final prev = _undoStack.removeLast();
    _applyJson(prev);
    return true;
  }

  void reset({int? playerCount}) {
    if (playerCount != null) {
      _playerCount = playerCount.clamp(2, 4);
    }
    grid = List<List<OrbCell>>.generate(
      rows,
      (_) => List<OrbCell>.generate(cols, (_) => const OrbCell()),
    );
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    _undoStack.clear();
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'rows': rows,
        'cols': cols,
        'playerCount': _playerCount,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'grid': grid
            .map((row) => row.map((cell) => cell.toJson()).toList())
            .toList(),
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    _playerCount = ((json['playerCount'] as num?) ?? _playerCount).toInt();
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    final rawGrid = json['grid'];
    if (rawGrid is List && rawGrid.length == rows) {
      for (int r = 0; r < rows; r++) {
        final rawRow = rawGrid[r];
        if (rawRow is List && rawRow.length == cols) {
          for (int c = 0; c < cols; c++) {
            final rawCell = rawRow[c];
            if (rawCell is Map<String, dynamic>) {
              grid[r][c] = OrbCell.fromJson(rawCell);
            }
          }
        }
      }
    }
  }

  static ChainReactionEngine fromJson(Map<String, dynamic> json) {
    final rows = ((json['rows'] as num?) ?? 8).toInt();
    final cols = ((json['cols'] as num?) ?? 6).toInt();
    final playerCount = ((json['playerCount'] as num?) ?? 2).toInt();
    final engine = ChainReactionEngine(
      rows: rows,
      cols: cols,
      playerCount: playerCount,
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
