import 'dart:math' as math;
import '../../core/models/game_meta.dart';

class MancalaSowResult {
  const MancalaSowResult({
    required this.startPit,
    required this.sownPath,
    required this.earnedBonusTurn,
    required this.capturedFromOpposite,
    required this.capturedCount,
  });

  final int startPit;
  final List<int> sownPath;
  final bool earnedBonusTurn;
  final int? capturedFromOpposite;
  final int capturedCount;
}

/// Pure Dart engine for Kalah / Mancala (2 rows × 6 pits + 2 stores).
/// Indices: 0..5 = P0 pits, 6 = P0 store, 7..12 = P1 pits, 13 = P1 store.
class MancalaEngine {
  MancalaEngine({this.vsBot = false}) {
    _init();
  }

  bool vsBot;
  late List<int> pits;
  int currentPlayer = 0;
  int moveCount = 0;
  bool earnedExtraTurn = false;
  int lastCaptureCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void _init() {
    pits = <int>[
      4, 4, 4, 4, 4, 4, 0, // P0 pits + store
      4, 4, 4, 4, 4, 4, 0, // P1 pits + store
    ];
    currentPlayer = 0;
    moveCount = 0;
    earnedExtraTurn = false;
    lastCaptureCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  int storeIndex(int player) => player == 0 ? 6 : 13;

  bool isOwnPit(int pitIndex, int player) {
    if (player == 0) return pitIndex >= 0 && pitIndex <= 5;
    return pitIndex >= 7 && pitIndex <= 12;
  }

  bool canSow(int pitIndex) {
    if (isFinished) return false;
    if (!isOwnPit(pitIndex, currentPlayer)) return false;
    return pits[pitIndex] > 0;
  }

  List<int> scores() => <int>[pits[6], pits[13]];

  MancalaSowResult? sowPit(int pitIndex) {
    if (!canSow(pitIndex)) return null;

    _undoStack.add(toJson(includeUndo: false));
    if (_undoStack.length > 60) _undoStack.removeAt(0);

    final mover = currentPlayer;
    final ownStore = storeIndex(mover);
    final oppStore = storeIndex(1 - mover);

    int seeds = pits[pitIndex];
    pits[pitIndex] = 0;

    final path = <int>[];
    int idx = pitIndex;
    while (seeds > 0) {
      idx = (idx + 1) % 14;
      if (idx == oppStore) continue;
      pits[idx]++;
      path.add(idx);
      seeds--;
    }

    moveCount++;
    bool bonus = false;
    int? capturedOppositePit;
    int captured = 0;

    if (idx == ownStore) {
      bonus = true;
    } else if (isOwnPit(idx, mover) && pits[idx] == 1) {
      final opposite = 12 - idx;
      if (pits[opposite] > 0) {
        captured = pits[opposite] + 1;
        pits[ownStore] += captured;
        pits[idx] = 0;
        pits[opposite] = 0;
        capturedOppositePit = opposite;
      }
    }

    earnedExtraTurn = bonus;
    lastCaptureCount = captured;

    if (_checkSweepAndFinish()) {
      earnedExtraTurn = false;
    } else if (!bonus) {
      currentPlayer = 1 - mover;
    }

    return MancalaSowResult(
      startPit: pitIndex,
      sownPath: path,
      earnedBonusTurn: bonus && !isFinished,
      capturedFromOpposite: capturedOppositePit,
      capturedCount: captured,
    );
  }

  bool _checkSweepAndFinish() {
    bool p0Empty = true;
    for (int i = 0; i <= 5; i++) {
      if (pits[i] > 0) {
        p0Empty = false;
        break;
      }
    }
    bool p1Empty = true;
    for (int i = 7; i <= 12; i++) {
      if (pits[i] > 0) {
        p1Empty = false;
        break;
      }
    }

    if (!p0Empty && !p1Empty) return false;

    for (int i = 0; i <= 5; i++) {
      pits[6] += pits[i];
      pits[i] = 0;
    }
    for (int i = 7; i <= 12; i++) {
      pits[13] += pits[i];
      pits[i] = 0;
    }

    isFinished = true;
    if (pits[6] > pits[13]) {
      winnerIndex = 0;
    } else if (pits[13] > pits[6]) {
      winnerIndex = 1;
    } else {
      winnerIndex = null;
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
    _init();
  }

  /// Minimax lookahead AI for Mancala tailored to [difficulty].
  int? chooseBotPit({
    int depth = 5,
    BotDifficulty difficulty = BotDifficulty.hard,
  }) {
    final validPits = <int>[];
    for (int i = 7; i <= 12; i++) {
      if (pits[i] > 0) validPits.add(i);
    }
    if (validPits.isEmpty) return null;
    if (difficulty == BotDifficulty.easy) {
      return validPits[math.Random().nextInt(validPits.length)];
    }

    final effectiveDepth = difficulty == BotDifficulty.superHard ? 6 : 2;
    int bestScore = -1000000;
    int bestPit = validPits.first;

    for (final pit in validPits) {
      final savedPits = List<int>.from(pits);
      final savedPlayer = currentPlayer;
      final savedMoves = moveCount;
      final savedFinished = isFinished;
      final savedWinner = winnerIndex;
      final savedBonus = earnedExtraTurn;
      final savedCap = lastCaptureCount;

      final res = _simulateSow(pit);
      final score = _minimax(
        res.earnedBonusTurn ? effectiveDepth : effectiveDepth - 1,
        -1000000,
        1000000,
        currentPlayer == 1,
      );

      pits = savedPits;
      currentPlayer = savedPlayer;
      moveCount = savedMoves;
      isFinished = savedFinished;
      winnerIndex = savedWinner;
      earnedExtraTurn = savedBonus;
      lastCaptureCount = savedCap;

      if (score > bestScore) {
        bestScore = score;
        bestPit = pit;
      }
    }
    return bestPit;
  }

  MancalaSowResult _simulateSow(int pitIndex) {
    final mover = currentPlayer;
    final ownStore = storeIndex(mover);
    final oppStore = storeIndex(1 - mover);
    int seeds = pits[pitIndex];
    pits[pitIndex] = 0;

    int idx = pitIndex;
    while (seeds > 0) {
      idx = (idx + 1) % 14;
      if (idx == oppStore) continue;
      pits[idx]++;
      seeds--;
    }

    bool bonus = false;
    if (idx == ownStore) {
      bonus = true;
    } else if (isOwnPit(idx, mover) && pits[idx] == 1) {
      final opp = 12 - idx;
      if (pits[opp] > 0) {
        pits[ownStore] += pits[opp] + 1;
        pits[idx] = 0;
        pits[opp] = 0;
      }
    }

    if (!_checkSweepAndFinish() && !bonus) {
      currentPlayer = 1 - mover;
    }

    return MancalaSowResult(
      startPit: pitIndex,
      sownPath: const <int>[],
      earnedBonusTurn: bonus && !isFinished,
      capturedFromOpposite: null,
      capturedCount: 0,
    );
  }

  int _minimax(int depth, int alpha, int beta, bool maximizing) {
    if (depth <= 0 || isFinished) {
      return (pits[13] - pits[6]) * 10 + _sideSum(1) - _sideSum(0);
    }

    final start = maximizing ? 7 : 0;
    final end = maximizing ? 12 : 5;
    final valid = <int>[
      for (int i = start; i <= end; i++)
        if (pits[i] > 0) i,
    ];
    if (valid.isEmpty) {
      return (pits[13] - pits[6]) * 10;
    }

    if (maximizing) {
      int best = -1000000;
      for (final pit in valid) {
        final saved = List<int>.from(pits);
        final sp = currentPlayer;
        final sf = isFinished;
        final sw = winnerIndex;

        final res = _simulateSow(pit);
        final nextMax = res.earnedBonusTurn;
        best = math.max(
          best,
          _minimax(nextMax ? depth - 1 : depth - 1, alpha, beta, nextMax),
        );

        pits = saved;
        currentPlayer = sp;
        isFinished = sf;
        winnerIndex = sw;

        alpha = math.max(alpha, best);
        if (alpha >= beta) break;
      }
      return best;
    } else {
      int best = 1000000;
      for (final pit in valid) {
        final saved = List<int>.from(pits);
        final sp = currentPlayer;
        final sf = isFinished;
        final sw = winnerIndex;

        final res = _simulateSow(pit);
        final nextMax = !res.earnedBonusTurn;
        best = math.min(
          best,
          _minimax(depth - 1, alpha, beta, nextMax),
        );

        pits = saved;
        currentPlayer = sp;
        isFinished = sf;
        winnerIndex = sw;

        beta = math.min(beta, best);
        if (alpha >= beta) break;
      }
      return best;
    }
  }

  int _sideSum(int player) {
    int sum = 0;
    final start = player == 0 ? 0 : 7;
    for (int i = start; i < start + 6; i++) {
      sum += pits[i];
    }
    return sum;
  }

  Map<String, dynamic> toJson({bool includeUndo = true}) => <String, dynamic>{
        'vsBot': vsBot,
        'pits': pits,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'earnedExtraTurn': earnedExtraTurn,
        'lastCaptureCount': lastCaptureCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        if (includeUndo) 'undoStack': _undoStack,
      };

  void _applyJson(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    earnedExtraTurn = (json['earnedExtraTurn'] as bool?) ?? false;
    lastCaptureCount = ((json['lastCaptureCount'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();

    final rawPits = json['pits'];
    if (rawPits is List && rawPits.length == 14) {
      pits = rawPits.map((e) => (e as num).toInt()).toList();
    }
  }

  static MancalaEngine fromJson(Map<String, dynamic> json) {
    final engine = MancalaEngine(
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
