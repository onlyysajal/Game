import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

/// Move representation for Nine Men's Morris.
class MorrisMove {
  const MorrisMove({
    required this.fromNode,
    required this.toNode,
    this.removeNode,
  });

  /// -1 during placement phase (Phase 1).
  final int fromNode;
  final int toNode;

  /// Optional enemy node removed when this move completes a mill.
  final int? removeNode;

  bool get isPlacement => fromNode < 0;
}

/// Pure Dart rules engine & 3-tier AI for Nine Men's Morris (24-node Mill).
class NineMensMorrisEngine {
  NineMensMorrisEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int nodeCount = 24;

  /// Normalized grid coordinates (0..6) for each of the 24 nodes.
  static const List<math.Point<int>> nodeCoords = <math.Point<int>>[
    // Outer ring (0..7)
    math.Point<int>(0, 0),
    math.Point<int>(3, 0),
    math.Point<int>(6, 0),
    math.Point<int>(6, 3),
    math.Point<int>(6, 6),
    math.Point<int>(3, 6),
    math.Point<int>(0, 6),
    math.Point<int>(0, 3),
    // Middle ring (8..15)
    math.Point<int>(1, 1),
    math.Point<int>(3, 1),
    math.Point<int>(5, 1),
    math.Point<int>(5, 3),
    math.Point<int>(5, 5),
    math.Point<int>(3, 5),
    math.Point<int>(1, 5),
    math.Point<int>(1, 3),
    // Inner ring (16..23)
    math.Point<int>(2, 2),
    math.Point<int>(3, 2),
    math.Point<int>(4, 2),
    math.Point<int>(4, 3),
    math.Point<int>(4, 4),
    math.Point<int>(3, 4),
    math.Point<int>(2, 4),
    math.Point<int>(2, 3),
  ];

  /// Adjacency list for each of the 24 nodes.
  static const List<List<int>> neighbors = <List<int>>[
    <int>[1, 7], // 0
    <int>[0, 2, 9], // 1
    <int>[1, 3], // 2
    <int>[2, 4, 11], // 3
    <int>[3, 5], // 4
    <int>[4, 6, 13], // 5
    <int>[5, 7], // 6
    <int>[0, 6, 15], // 7
    <int>[9, 15], // 8
    <int>[1, 8, 10, 17], // 9
    <int>[9, 11], // 10
    <int>[3, 10, 12, 19], // 11
    <int>[11, 13], // 12
    <int>[5, 12, 14, 21], // 13
    <int>[13, 15], // 14
    <int>[7, 8, 14, 23], // 15
    <int>[17, 23], // 16
    <int>[9, 16, 18], // 17
    <int>[17, 19], // 18
    <int>[11, 18, 20], // 19
    <int>[19, 21], // 20
    <int>[13, 20, 22], // 21
    <int>[21, 23], // 22
    <int>[15, 16, 22], // 23
  ];

  /// All 16 possible 3-in-a-row mills.
  static const List<List<int>> mills = <List<int>>[
    <int>[0, 1, 2],
    <int>[2, 3, 4],
    <int>[4, 5, 6],
    <int>[6, 7, 0],
    <int>[8, 9, 10],
    <int>[10, 11, 12],
    <int>[12, 13, 14],
    <int>[14, 15, 8],
    <int>[16, 17, 18],
    <int>[18, 19, 20],
    <int>[20, 21, 22],
    <int>[22, 23, 16],
    <int>[1, 9, 17],
    <int>[3, 11, 19],
    <int>[5, 13, 21],
    <int>[7, 15, 23],
  ];

  bool vsBot;
  late List<int?> nodes;
  late List<int> piecesToPlace;
  late List<int> capturedCount;
  int currentPlayer = 0;
  int moveCount = 0;
  int movesWithoutCapture = 0;
  bool pendingCapture = false;
  bool isFinished = false;
  int? winnerIndex;
  int? lastPlacedOrMovedTo;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    nodes = List<int?>.filled(nodeCount, null);
    piecesToPlace = <int>[9, 9];
    capturedCount = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    movesWithoutCapture = 0;
    pendingCapture = false;
    isFinished = false;
    winnerIndex = null;
    lastPlacedOrMovedTo = null;
    _undoStack.clear();
  }

  int onBoardCount(int player) {
    int count = 0;
    for (final v in nodes) {
      if (v == player) count++;
    }
    return count;
  }

  int totalPiecesRemaining(int player) =>
      piecesToPlace[player] + onBoardCount(player);

  /// 1 = Place, 2 = Slide, 3 = Fly.
  int phaseFor(int player) {
    if (piecesToPlace[player] > 0) return 1;
    if (onBoardCount(player) == 3) return 3;
    return 2;
  }

  bool isInMill(int node, int player, [List<int?>? boardState]) {
    final b = boardState ?? nodes;
    if (b[node] != player) return false;
    for (final m in mills) {
      if (m.contains(node) &&
          b[m[0]] == player &&
          b[m[1]] == player &&
          b[m[2]] == player) {
        return true;
      }
    }
    return false;
  }

  /// All mills currently formed on the board, mapped to their owning player.
  List<List<int>> activeMillsFor(int player) {
    final result = <List<int>>[];
    for (final m in mills) {
      if (nodes[m[0]] == player &&
          nodes[m[1]] == player &&
          nodes[m[2]] == player) {
        result.add(m);
      }
    }
    return result;
  }

  /// Legal enemy nodes that can be removed during [pendingCapture].
  List<int> legalRemovalsFor(int player, [List<int?>? boardState]) {
    final b = boardState ?? nodes;
    final enemy = 1 - player;
    final nonMill = <int>[];
    final allEnemy = <int>[];
    for (int i = 0; i < nodeCount; i++) {
      if (b[i] == enemy) {
        allEnemy.add(i);
        if (!isInMill(i, enemy, b)) {
          nonMill.add(i);
        }
      }
    }
    return nonMill.isNotEmpty ? nonMill : allEnemy;
  }

  /// Legal destination nodes when moving from [fromNode] (Phase 2 or 3).
  List<int> legalDestinationsFrom(int fromNode) {
    if (isFinished || pendingCapture) return const <int>[];
    if (piecesToPlace[currentPlayer] > 0) return const <int>[];
    if (nodes[fromNode] != currentPlayer) return const <int>[];
    if (onBoardCount(currentPlayer) == 3) {
      return <int>[
        for (int i = 0; i < nodeCount; i++)
          if (nodes[i] == null) i,
      ];
    }
    return <int>[
      for (final n in neighbors[fromNode])
        if (nodes[n] == null) n,
    ];
  }

  bool hasAnyMove(int player, List<int?> boardState, int toPlace) {
    if (toPlace > 0) {
      return boardState.any((e) => e == null);
    }
    int count = 0;
    for (final v in boardState) {
      if (v == player) count++;
    }
    if (count < 3) return false;
    if (count == 3) {
      return boardState.any((e) => e == null);
    }
    for (int i = 0; i < nodeCount; i++) {
      if (boardState[i] == player) {
        for (final n in neighbors[i]) {
          if (boardState[n] == null) return true;
        }
      }
    }
    return false;
  }

  void _pushUndo() {
    _undoStack.add(toJson());
    if (_undoStack.length > 60) {
      _undoStack.removeAt(0);
    }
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

  bool placeAt(int node) {
    if (isFinished || pendingCapture) return false;
    if (piecesToPlace[currentPlayer] <= 0) return false;
    if (node < 0 || node >= nodeCount || nodes[node] != null) return false;

    _pushUndo();
    nodes[node] = currentPlayer;
    piecesToPlace[currentPlayer]--;
    lastPlacedOrMovedTo = node;
    moveCount++;

    if (isInMill(node, currentPlayer) &&
        legalRemovalsFor(currentPlayer).isNotEmpty) {
      pendingCapture = true;
      return true;
    }

    _advanceTurn();
    return true;
  }

  bool movePiece(int fromNode, int toNode) {
    if (isFinished || pendingCapture) return false;
    if (piecesToPlace[currentPlayer] > 0) return false;
    if (!legalDestinationsFrom(fromNode).contains(toNode)) return false;

    _pushUndo();
    nodes[fromNode] = null;
    nodes[toNode] = currentPlayer;
    lastPlacedOrMovedTo = toNode;
    moveCount++;
    movesWithoutCapture++;

    if (isInMill(toNode, currentPlayer) &&
        legalRemovalsFor(currentPlayer).isNotEmpty) {
      pendingCapture = true;
      return true;
    }

    _advanceTurn();
    return true;
  }

  bool removeEnemyPiece(int node) {
    if (isFinished || !pendingCapture) return false;
    final legal = legalRemovalsFor(currentPlayer);
    if (!legal.contains(node)) return false;

    _pushUndo();
    nodes[node] = null;
    capturedCount[currentPlayer]++;
    pendingCapture = false;
    movesWithoutCapture = 0;

    final enemy = 1 - currentPlayer;
    if (piecesToPlace[enemy] == 0 && onBoardCount(enemy) < 3) {
      isFinished = true;
      winnerIndex = currentPlayer;
      return true;
    }

    _advanceTurn();
    return true;
  }

  void _advanceTurn() {
    final next = 1 - currentPlayer;
    currentPlayer = next;

    if (piecesToPlace[next] == 0 && onBoardCount(next) < 3) {
      isFinished = true;
      winnerIndex = 1 - next;
      return;
    }
    if (!hasAnyMove(next, nodes, piecesToPlace[next])) {
      isFinished = true;
      winnerIndex = 1 - next;
      return;
    }
    if (piecesToPlace[0] == 0 &&
        piecesToPlace[1] == 0 &&
        movesWithoutCapture >= 60) {
      isFinished = true;
      winnerIndex = null;
    }
  }

  /// Generates all complete turn actions (placement/move + optional capture).
  List<MorrisMove> generateAllTurns(
    int player,
    List<int?> boardState,
    List<int> toPlace,
  ) {
    final turns = <MorrisMove>[];
    if (toPlace[player] > 0) {
      for (int i = 0; i < nodeCount; i++) {
        if (boardState[i] == null) {
          boardState[i] = player;
          if (isInMill(i, player, boardState)) {
            final removals = legalRemovalsFor(player, boardState);
            if (removals.isEmpty) {
              turns.add(MorrisMove(fromNode: -1, toNode: i));
            } else {
              for (final rem in removals) {
                turns.add(MorrisMove(fromNode: -1, toNode: i, removeNode: rem));
              }
            }
          } else {
            turns.add(MorrisMove(fromNode: -1, toNode: i));
          }
          boardState[i] = null;
        }
      }
      return turns;
    }

    int count = 0;
    for (final v in boardState) {
      if (v == player) count++;
    }
    if (count < 3) return turns;

    final canFly = count == 3;
    for (int from = 0; from < nodeCount; from++) {
      if (boardState[from] != player) continue;
      final dests = canFly
          ? <int>[
              for (int i = 0; i < nodeCount; i++)
                if (boardState[i] == null) i,
            ]
          : <int>[
              for (final n in neighbors[from])
                if (boardState[n] == null) n,
            ];

      for (final to in dests) {
        boardState[from] = null;
        boardState[to] = player;
        if (isInMill(to, player, boardState)) {
          final removals = legalRemovalsFor(player, boardState);
          if (removals.isEmpty) {
            turns.add(MorrisMove(fromNode: from, toNode: to));
          } else {
            for (final rem in removals) {
              turns.add(
                MorrisMove(fromNode: from, toNode: to, removeNode: rem),
              );
            }
          }
        } else {
          turns.add(MorrisMove(fromNode: from, toNode: to));
        }
        boardState[to] = null;
        boardState[from] = player;
      }
    }
    return turns;
  }

  /// Chooses an AI move (either a full [MorrisMove] or just a removal if [pendingCapture]).
  MorrisMove chooseBotTurn(BotDifficulty difficulty) {
    final rng = math.Random();

    if (pendingCapture) {
      final removals = legalRemovalsFor(currentPlayer);
      if (difficulty == BotDifficulty.easy) {
        return MorrisMove(
          fromNode: -1,
          toNode: -1,
          removeNode: removals[rng.nextInt(removals.length)],
        );
      }
      int bestRem = removals.first;
      int bestScore = -999999;
      final b = List<int?>.from(nodes);
      for (final r in removals) {
        b[r] = null;
        final s = _evaluate(b, piecesToPlace, currentPlayer);
        b[r] = 1 - currentPlayer;
        if (s > bestScore) {
          bestScore = s;
          bestRem = r;
        }
      }
      return MorrisMove(fromNode: -1, toNode: -1, removeNode: bestRem);
    }

    final b = List<int?>.from(nodes);
    final tp = List<int>.from(piecesToPlace);
    final moves = generateAllTurns(currentPlayer, b, tp);
    if (moves.isEmpty) {
      return const MorrisMove(fromNode: -1, toNode: -1);
    }

    if (difficulty == BotDifficulty.easy) {
      return moves[rng.nextInt(moves.length)];
    }

    if (difficulty == BotDifficulty.hard) {
      int bestScore = -999999;
      final tied = <MorrisMove>[];
      for (final m in moves) {
        final undoInfo = _simulateApply(b, tp, currentPlayer, m);
        final score = _evaluate(b, tp, currentPlayer);
        _simulateUndo(b, tp, currentPlayer, m, undoInfo);
        if (score > bestScore) {
          bestScore = score;
          tied
            ..clear()
            ..add(m);
        } else if (score == bestScore) {
          tied.add(m);
        }
      }
      return tied[rng.nextInt(tied.length)];
    }

    // Super Hard: depth-3 alpha-beta during placement/flying or depth-2/3 in sliding.
    final int depth = (tp[0] + tp[1] > 0) ? 2 : 3;
    int bestScore = -999999;
    final bestMoves = <MorrisMove>[];
    int alpha = -999999;
    const int beta = 999999;

    // Order captures first for better alpha-beta pruning.
    moves.sort((a, c) {
      final ac = a.removeNode != null ? 1 : 0;
      final cc = c.removeNode != null ? 1 : 0;
      return cc.compareTo(ac);
    });

    for (final m in moves) {
      final undoInfo = _simulateApply(b, tp, currentPlayer, m);
      final score = -_alphaBeta(
        b,
        tp,
        1 - currentPlayer,
        depth - 1,
        -beta,
        -alpha,
      );
      _simulateUndo(b, tp, currentPlayer, m, undoInfo);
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

  int _alphaBeta(
    List<int?> b,
    List<int> tp,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    final enemy = 1 - player;
    int playerOnBoard = 0;
    int enemyOnBoard = 0;
    for (final v in b) {
      if (v == player) playerOnBoard++;
      if (v == enemy) enemyOnBoard++;
    }
    if (tp[player] == 0 && playerOnBoard < 3) return -50000 - depth * 100;
    if (tp[enemy] == 0 && enemyOnBoard < 3) return 50000 + depth * 100;

    final moves = generateAllTurns(player, b, tp);
    if (moves.isEmpty) return -50000 - depth * 100;
    if (depth <= 0) return _evaluate(b, tp, player);

    // Cap branching factor gently in flying phase if huge.
    moves.sort((a, c) {
      final ac = a.removeNode != null ? 1 : 0;
      final cc = c.removeNode != null ? 1 : 0;
      return cc.compareTo(ac);
    });
    final limit = moves.length > 28 ? 28 : moves.length;

    int best = -999999;
    for (int i = 0; i < limit; i++) {
      final m = moves[i];
      final undo = _simulateApply(b, tp, player, m);
      final val = -_alphaBeta(b, tp, enemy, depth - 1, -beta, -alpha);
      _simulateUndo(b, tp, player, m, undo);
      if (val > best) best = val;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  int? _simulateApply(
    List<int?> b,
    List<int> tp,
    int player,
    MorrisMove m,
  ) {
    if (m.fromNode < 0) {
      b[m.toNode] = player;
      tp[player]--;
    } else {
      b[m.fromNode] = null;
      b[m.toNode] = player;
    }
    int? removedOwner;
    if (m.removeNode != null) {
      removedOwner = b[m.removeNode!];
      b[m.removeNode!] = null;
    }
    return removedOwner;
  }

  void _simulateUndo(
    List<int?> b,
    List<int> tp,
    int player,
    MorrisMove m,
    int? removedOwner,
  ) {
    if (m.removeNode != null) {
      b[m.removeNode!] = removedOwner;
    }
    if (m.fromNode < 0) {
      b[m.toNode] = null;
      tp[player]++;
    } else {
      b[m.toNode] = null;
      b[m.fromNode] = player;
    }
  }

  int _evaluate(List<int?> b, List<int> tp, int player) {
    final enemy = 1 - player;
    int pCount = tp[player];
    int eCount = tp[enemy];
    int pBoard = 0;
    int eBoard = 0;
    int pMobility = 0;
    int eMobility = 0;
    int pIntersections = 0;
    int eIntersections = 0;

    for (int i = 0; i < nodeCount; i++) {
      final owner = b[i];
      if (owner == player) {
        pCount++;
        pBoard++;
        pIntersections += neighbors[i].length;
        for (final n in neighbors[i]) {
          if (b[n] == null) pMobility++;
        }
      } else if (owner == enemy) {
        eCount++;
        eBoard++;
        eIntersections += neighbors[i].length;
        for (final n in neighbors[i]) {
          if (b[n] == null) eMobility++;
        }
      }
    }

    if (tp[enemy] == 0 && eBoard < 3) return 40000;
    if (tp[player] == 0 && pBoard < 3) return -40000;

    int pMills = 0;
    int eMills = 0;
    int pTwo = 0;
    int eTwo = 0;
    int pBlocked = 0;
    int eBlocked = 0;

    for (final m in mills) {
      int pc = 0;
      int ec = 0;
      int emp = 0;
      for (final idx in m) {
        if (b[idx] == player) {
          pc++;
        } else if (b[idx] == enemy) {
          ec++;
        } else {
          emp++;
        }
      }
      if (pc == 3) {
        pMills++;
      } else if (ec == 3) {
        eMills++;
      } else if (pc == 2 && emp == 1) {
        pTwo++;
      } else if (ec == 2 && emp == 1) {
        eTwo++;
      } else if (ec == 2 && pc == 1) {
        eBlocked++;
      } else if (pc == 2 && ec == 1) {
        pBlocked++;
      }
    }

    return (pCount - eCount) * 140 +
        (pMills - eMills) * 42 +
        (pTwo - eTwo) * 28 +
        (eBlocked - pBlocked) * 14 +
        (pMobility - eMobility) * 7 +
        (pIntersections - eIntersections) * 3;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'nodes': nodes,
        'piecesToPlace': piecesToPlace,
        'capturedCount': capturedCount,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'movesWithoutCapture': movesWithoutCapture,
        'pendingCapture': pendingCapture,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastPlacedOrMovedTo': lastPlacedOrMovedTo,
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawNodes = json['nodes'];
    if (rawNodes is List && rawNodes.length == nodeCount) {
      nodes = rawNodes
          .map((e) => e == null ? null : (e as num).toInt())
          .toList();
    }
    final rawPlace = json['piecesToPlace'];
    if (rawPlace is List && rawPlace.length == 2) {
      piecesToPlace = rawPlace.map((e) => (e as num).toInt()).toList();
    }
    final rawCap = json['capturedCount'];
    if (rawCap is List && rawCap.length == 2) {
      capturedCount = rawCap.map((e) => (e as num).toInt()).toList();
    }
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    movesWithoutCapture = ((json['movesWithoutCapture'] as num?) ?? 0).toInt();
    pendingCapture = (json['pendingCapture'] as bool?) ?? false;
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    lastPlacedOrMovedTo = (json['lastPlacedOrMovedTo'] as num?)?.toInt();
  }

  static NineMensMorrisEngine fromJson(Map<String, dynamic> json) {
    final engine = NineMensMorrisEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive Nine Men's Morris game screen.
class NineMensMorrisScreen extends StatefulWidget {
  const NineMensMorrisScreen({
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
  State<NineMensMorrisScreen> createState() => _NineMensMorrisScreenState();
}

class _NineMensMorrisScreenState extends State<NineMensMorrisScreen> {
  late NineMensMorrisEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int? _selectedNode;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.nineMensMorris);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = NineMensMorrisEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.nineMensMorris);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = NineMensMorrisEngine(
        vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      );
      _sessionId = 'nmm_${DateTime.now().millisecondsSinceEpoch}';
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
        gameId: GameId.nineMensMorris,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.capturedCount),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) {
        setState(() => _isNewHighScore = isNew);
      }
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.nineMensMorris,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: List<int>.from(_engine.capturedCount),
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
      _botTimer = Timer(const Duration(milliseconds: 460), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotTurn(_difficulty);
        if (_engine.pendingCapture && move.removeNode != null) {
          _engine.removeEnemyPiece(move.removeNode!);
          _afterMove(sound: ArcadeSfx.capture);
        } else if (move.toNode >= 0) {
          final ok = move.isPlacement
              ? _engine.placeAt(move.toNode)
              : _engine.movePiece(move.fromNode, move.toNode);
          if (ok) {
            if (_engine.pendingCapture && move.removeNode != null) {
              ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
              setState(() {});
              // Brief dramatic pause before bot picks the enemy piece to remove.
              _botTimer = Timer(const Duration(milliseconds: 380), () {
                if (!mounted || _engine.isFinished) return;
                _engine.removeEnemyPiece(move.removeNode!);
                _afterMove(sound: ArcadeSfx.capture);
              });
            } else {
              _afterMove(sound: ArcadeSfx.move);
            }
          }
        }
      });
    }
  }

  Future<void> _afterMove({required ArcadeSfx sound}) async {
    ArcadeAudioService.instance.playSfx(sound);
    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    } else if (_engine.pendingCapture) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    }

    setState(() {
      _selectedNode = null;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });
    await _persistState();
    _maybeTriggerBot();
  }

  void _handleNodeTap(int node) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_engine.pendingCapture) {
      final legal = _engine.legalRemovalsFor(_engine.currentPlayer);
      if (legal.contains(node)) {
        _engine.removeEnemyPiece(node);
        _afterMove(sound: ArcadeSfx.capture);
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      return;
    }

    final phase = _engine.phaseFor(_engine.currentPlayer);
    if (phase == 1) {
      if (_engine.nodes[node] == null) {
        _engine.placeAt(node);
        _afterMove(sound: ArcadeSfx.move);
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      return;
    }

    // Phase 2 or 3: Slide or Fly.
    if (_selectedNode != null) {
      if (_selectedNode == node) {
        setState(() => _selectedNode = null);
        return;
      }
      final dests = _engine.legalDestinationsFrom(_selectedNode!);
      if (dests.contains(node)) {
        _engine.movePiece(_selectedNode!, node);
        _afterMove(sound: ArcadeSfx.move);
        return;
      }
    }

    if (_engine.nodes[node] == _engine.currentPlayer &&
        _engine.legalDestinationsFrom(node).isNotEmpty) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() => _selectedNode = node);
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo(toHumanTurn: _engine.vsBot)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _selectedNode = null);
      _persistState();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'nmm_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedNode = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _persistState();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.nineMensMorris);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final phase = _engine.phaseFor(_engine.currentPlayer);

    final Set<int> removableNodes = (_engine.pendingCapture && !isBotTurn)
        ? _engine.legalRemovalsFor(_engine.currentPlayer).toSet()
        : const <int>{};
    final Set<int> legalTargets = (!isBotTurn &&
            !_engine.pendingCapture &&
            _selectedNode != null)
        ? _engine.legalDestinationsFrom(_selectedNode!).toSet()
        : const <int>{};

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = _engine.pendingCapture
          ? 'Bot formed a Mill! Selecting piece to remove...'
          : 'Bot (${_difficulty.label}) is thinking...';
    } else if (_engine.pendingCapture) {
      status = 'MILL FORMED! Tap a pulsing enemy piece to remove it';
    } else if (phase == 1) {
      status =
          'Phase 1 · Place piece (${_engine.piecesToPlace[_engine.currentPlayer]} left in hand)';
    } else if (phase == 3) {
      status = 'Phase 3 · FLYING! Jump 3-piece squad to ANY empty node';
    } else {
      status = _selectedNode == null
          ? 'Phase 2 · Tap one of your pieces to slide'
          : 'Tap a glowing connected node to slide';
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
      scores: List<int>.from(_engine.capturedCount),
      vsBot: _engine.vsBot,
      scoreUnit: ' cap',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Match ended in a stalemate draw after 60 quiet moves!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} dominated the Mill in ${_engine.moveCount} moves!',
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
      board: LayoutBuilder(
        builder: (context, constraints) {
          const trayHeight = 44.0;
          final maxSquare = math.min(
            constraints.maxWidth,
            math.max(180.0, constraints.maxHeight - trayHeight - 10),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: maxSquare,
                height: trayHeight,
                child: _MorrisHandBar(
                  piecesToPlace: _engine.piecesToPlace,
                  onBoard: <int>[
                    _engine.onBoardCount(0),
                    _engine.onBoardCount(1),
                  ],
                  activePlayer: _engine.currentPlayer,
                  playerNames: _playerNames,
                  vsBot: _engine.vsBot,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: maxSquare,
                height: maxSquare,
                child: Container(
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.55),
                      width: 2,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.16),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                  child: LayoutBuilder(
                    builder: (context, boardBox) {
                      final side = boardBox.maxWidth;
                      final pad = side * 0.105;
                      final span = side - pad * 2;
                      final nodeSize = (side * 0.115).clamp(28.0, 46.0);
                      final p0Mills = _engine.activeMillsFor(0);
                      final p1Mills = _engine.activeMillsFor(1);

                      return Stack(
                        children: <Widget>[
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _MorrisBoardPainter(
                                padding: pad,
                                p0Mills: p0Mills,
                                p1Mills: p1Mills,
                                nodes: _engine.nodes,
                                activeColor: activeColor,
                              ),
                            ),
                          ),
                          for (int i = 0; i < NineMensMorrisEngine.nodeCount; i++)
                            Positioned(
                              left: pad +
                                  (NineMensMorrisEngine.nodeCoords[i].x / 6.0) *
                                      span -
                                  nodeSize / 2,
                              top: pad +
                                  (NineMensMorrisEngine.nodeCoords[i].y / 6.0) *
                                      span -
                                  nodeSize / 2,
                              width: nodeSize,
                              height: nodeSize,
                              child: _MorrisNodeWidget(
                                owner: _engine.nodes[i],
                                isSelected: _selectedNode == i,
                                isTarget: legalTargets.contains(i) ||
                                    (!isBotTurn &&
                                        !_engine.pendingCapture &&
                                        phase == 1 &&
                                        _engine.nodes[i] == null),
                                isRemovable: removableNodes.contains(i),
                                isLastAction: _engine.lastPlacedOrMovedTo == i,
                                activeColor: activeColor,
                                onTap: () => _handleNodeTap(i),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MorrisHandBar extends StatelessWidget {
  const _MorrisHandBar({
    required this.piecesToPlace,
    required this.onBoard,
    required this.activePlayer,
    required this.playerNames,
    required this.vsBot,
  });

  final List<int> piecesToPlace;
  final List<int> onBoard;
  final int activePlayer;
  final List<String> playerNames;
  final bool vsBot;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _TrayPill(
            playerIndex: 0,
            toPlace: piecesToPlace[0],
            onBoard: onBoard[0],
            isActive: activePlayer == 0,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TrayPill(
            playerIndex: 1,
            toPlace: piecesToPlace[1],
            onBoard: onBoard[1],
            isActive: activePlayer == 1,
          ),
        ),
      ],
    );
  }
}

class _TrayPill extends StatelessWidget {
  const _TrayPill({
    required this.playerIndex,
    required this.toPlace,
    required this.onBoard,
    required this.isActive,
  });

  final int playerIndex;
  final int toPlace;
  final int onBoard;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final color = ArcadeColors.playerColor(playerIndex);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isActive
            ? color.withValues(alpha: 0.14)
            : ArcadeColors.bgSurface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isActive ? color.withValues(alpha: 0.65) : ArcadeColors.borderSubtle,
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: <BoxShadow>[
                BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                toPlace > 0
                    ? 'Hand: $toPlace · Board: $onBoard'
                    : 'On Board: $onBoard${onBoard == 3 ? " (FLY)" : ""}',
                style: TextStyle(
                  color: isActive ? ArcadeColors.textPrimary : ArcadeColors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MorrisBoardPainter extends CustomPainter {
  const _MorrisBoardPainter({
    required this.padding,
    required this.p0Mills,
    required this.p1Mills,
    required this.nodes,
    required this.activeColor,
  });

  final double padding;
  final List<List<int>> p0Mills;
  final List<List<int>> p1Mills;
  final List<int?> nodes;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final span = size.width - padding * 2;
    Offset pt(int idx) {
      final c = NineMensMorrisEngine.nodeCoords[idx];
      return Offset(
        padding + (c.x / 6.0) * span,
        padding + (c.y / 6.0) * span,
      );
    }

    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // 3 concentric squares
    for (int ring = 0; ring < 3; ring++) {
      final base = ring * 8;
      final rect = Rect.fromPoints(pt(base), pt(base + 4));
      canvas.drawRect(rect, basePaint);
    }

    // 4 spokes
    canvas.drawLine(pt(1), pt(17), basePaint);
    canvas.drawLine(pt(3), pt(19), basePaint);
    canvas.drawLine(pt(5), pt(21), basePaint);
    canvas.drawLine(pt(7), pt(23), basePaint);

    // Highlight formed mills
    void drawMillSet(List<List<int>> millList, Color color) {
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.45)
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      final corePaint = Paint()
        ..color = color
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round;

      for (final m in millList) {
        final a = pt(m[0]);
        final c = pt(m[2]);
        canvas.drawLine(a, c, glowPaint);
        canvas.drawLine(a, c, corePaint);
      }
    }

    drawMillSet(p0Mills, ArcadeColors.playerColor(0));
    drawMillSet(p1Mills, ArcadeColors.playerColor(1));

    // Small intersection dots underneath nodes
    final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.35);
    for (int i = 0; i < NineMensMorrisEngine.nodeCount; i++) {
      if (nodes[i] == null) {
        canvas.drawCircle(pt(i), 4.2, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MorrisBoardPainter oldDelegate) => true;
}

class _MorrisNodeWidget extends StatelessWidget {
  const _MorrisNodeWidget({
    required this.owner,
    required this.isSelected,
    required this.isTarget,
    required this.isRemovable,
    required this.isLastAction,
    required this.activeColor,
    required this.onTap,
  });

  final int? owner;
  final bool isSelected;
  final bool isTarget;
  final bool isRemovable;
  final bool isLastAction;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pieceColor = owner != null ? ArcadeColors.playerColor(owner!) : null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: owner != null ? 30 : (isTarget ? 22 : 20),
          height: owner != null ? 30 : (isTarget ? 22 : 20),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pieceColor ??
                (isTarget
                    ? activeColor.withValues(alpha: 0.22)
                    : Colors.transparent),
            gradient: pieceColor != null
                ? RadialGradient(
                    center: const Alignment(-0.3, -0.35),
                    colors: <Color>[
                      Colors.white.withValues(alpha: 0.72),
                      pieceColor,
                      Color.lerp(pieceColor, Colors.black, 0.35)!,
                    ],
                    stops: const <double>[0.0, 0.42, 1.0],
                  )
                : null,
            border: isRemovable
                ? Border.all(color: ArcadeColors.amber, width: 2.8)
                : isSelected
                    ? Border.all(color: Colors.white, width: 2.6)
                    : isTarget && owner == null
                        ? Border.all(
                            color: activeColor.withValues(alpha: 0.85),
                            width: 1.8,
                          )
                        : isLastAction && owner != null
                            ? Border.all(
                                color: Colors.white.withValues(alpha: 0.6),
                                width: 1.5,
                              )
                            : null,
            boxShadow: pieceColor != null
                ? <BoxShadow>[
                    BoxShadow(
                      color: (isRemovable ? ArcadeColors.amber : pieceColor)
                          .withValues(alpha: isSelected || isRemovable ? 0.85 : 0.45),
                      blurRadius: isSelected || isRemovable ? 14 : 7,
                    ),
                  ]
                : null,
          ),
          child: isRemovable
              ? const Icon(Icons.close_rounded, size: 15, color: Colors.white)
              : null,
        ),
      ),
    );
  }
}
