import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

/// Special board locations for Backgammon moves.
abstract final class BackgammonSpot {
  static const int bar = -100;
  static const int bearOff = -200;
}

/// A single checker move using one die value.
class BackgammonMove {
  const BackgammonMove({
    required this.from,
    required this.to,
    required this.die,
    this.isHit = false,
  });

  final int from;
  final int to;
  final int die;
  final bool isHit;

  @override
  bool operator ==(Object other) =>
      other is BackgammonMove &&
      other.from == from &&
      other.to == to &&
      other.die == die;

  @override
  int get hashCode => Object.hash(from, to, die);
}

class _TurnSequence {
  const _TurnSequence({
    required this.moves,
    required this.points,
    required this.bar,
    required this.borneOff,
  });

  final List<BackgammonMove> moves;
  final List<int> points;
  final List<int> bar;
  final List<int> borneOff;
}

/// Pure Dart Backgammon rules engine & 3-tier AI.
///
/// Player 0 (+) moves 23 -> 0 and bears off at [BackgammonSpot.bearOff].
/// Player 1 (-) moves 0 -> 23 and bears off at [BackgammonSpot.bearOff].
class BackgammonEngine {
  BackgammonEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  final math.Random _rng = math.Random();

  bool vsBot;
  late List<int> points;
  late List<int> bar;
  late List<int> borneOff;
  int currentPlayer = 0;
  int moveCount = 0;
  bool hasRolled = false;
  List<int> diceRoll = <int>[];
  List<int> remainingDice = <int>[];
  bool isFinished = false;
  int? winnerIndex;
  String? lastTurnNotice;
  int? lastMovedTo;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    points = List<int>.filled(24, 0);
    // Standard Backgammon starting layout
    points[23] = 2;
    points[12] = 5;
    points[7] = 3;
    points[5] = 5;

    points[0] = -2;
    points[11] = -5;
    points[16] = -3;
    points[18] = -5;

    bar = <int>[0, 0];
    borneOff = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    hasRolled = false;
    diceRoll = <int>[];
    remainingDice = <int>[];
    isFinished = false;
    winnerIndex = null;
    lastTurnNotice = null;
    lastMovedTo = null;
    _undoStack.clear();
  }

  int pipCount(int player) {
    int total = 0;
    if (player == 0) {
      total += bar[0] * 25;
      for (int i = 0; i < 24; i++) {
        if (points[i] > 0) total += points[i] * (i + 1);
      }
    } else {
      total += bar[1] * 25;
      for (int i = 0; i < 24; i++) {
        if (points[i] < 0) total += (-points[i]) * (24 - i);
      }
    }
    return total;
  }

  bool _isPointOpen(List<int> pts, int idx, int player) {
    if (idx < 0 || idx >= 24) return false;
    return player == 0 ? pts[idx] >= -1 : pts[idx] <= 1;
  }

  bool _canBearOff(List<int> pts, List<int> b, int player) {
    if (b[player] > 0) return false;
    if (player == 0) {
      for (int i = 6; i < 24; i++) {
        if (pts[i] > 0) return false;
      }
      return true;
    } else {
      for (int i = 0; i < 18; i++) {
        if (pts[i] < 0) return false;
      }
      return true;
    }
  }

  List<BackgammonMove> _rawMovesForDie(
    List<int> pts,
    List<int> b,
    int player,
    int die,
  ) {
    final moves = <BackgammonMove>[];
    if (b[player] > 0) {
      final entry = player == 0 ? 24 - die : die - 1;
      if (_isPointOpen(pts, entry, player)) {
        final hit = player == 0 ? pts[entry] == -1 : pts[entry] == 1;
        moves.add(
          BackgammonMove(
            from: BackgammonSpot.bar,
            to: entry,
            die: die,
            isHit: hit,
          ),
        );
      }
      return moves;
    }

    final dir = player == 0 ? -1 : 1;
    for (int i = 0; i < 24; i++) {
      final mine = player == 0 ? pts[i] > 0 : pts[i] < 0;
      if (!mine) continue;
      final target = i + dir * die;
      if (target >= 0 && target < 24 && _isPointOpen(pts, target, player)) {
        final hit = player == 0 ? pts[target] == -1 : pts[target] == 1;
        moves.add(BackgammonMove(from: i, to: target, die: die, isHit: hit));
      }
    }

    if (_canBearOff(pts, b, player)) {
      if (player == 0) {
        final exact = die - 1;
        if (pts[exact] > 0) {
          moves.add(
            BackgammonMove(
              from: exact,
              to: BackgammonSpot.bearOff,
              die: die,
            ),
          );
        } else {
          int highest = -1;
          for (int i = 5; i >= 0; i--) {
            if (pts[i] > 0) {
              highest = i;
              break;
            }
          }
          if (highest >= 0 && highest < exact) {
            moves.add(
              BackgammonMove(
                from: highest,
                to: BackgammonSpot.bearOff,
                die: die,
              ),
            );
          }
        }
      } else {
        final exact = 24 - die;
        if (pts[exact] < 0) {
          moves.add(
            BackgammonMove(
              from: exact,
              to: BackgammonSpot.bearOff,
              die: die,
            ),
          );
        } else {
          int lowest = 24;
          for (int i = 18; i < 24; i++) {
            if (pts[i] < 0) {
              lowest = i;
              break;
            }
          }
          if (lowest < 24 && lowest > exact) {
            moves.add(
              BackgammonMove(
                from: lowest,
                to: BackgammonSpot.bearOff,
                die: die,
              ),
            );
          }
        }
      }
    }
    return moves;
  }

  void _applyRawMove(
    List<int> pts,
    List<int> b,
    List<int> off,
    int player,
    BackgammonMove m,
  ) {
    final sign = player == 0 ? 1 : -1;
    final enemy = 1 - player;
    if (m.from == BackgammonSpot.bar) {
      b[player]--;
    } else {
      pts[m.from] -= sign;
    }

    if (m.to == BackgammonSpot.bearOff) {
      off[player]++;
    } else {
      if (player == 0 && pts[m.to] == -1) {
        pts[m.to] = 0;
        b[enemy]++;
      } else if (player == 1 && pts[m.to] == 1) {
        pts[m.to] = 0;
        b[enemy]++;
      }
      pts[m.to] += sign;
    }
  }

  String _stateKey(List<int> pts, List<int> b, List<int> off) =>
      '${pts.join(",")}|${b[0]},${b[1]}|${off[0]},${off[1]}';

  List<_TurnSequence> _generateValidTurnSequences() {
    if (!hasRolled || remainingDice.isEmpty || isFinished) {
      return const <_TurnSequence>[];
    }

    final allLeafs = <_TurnSequence>[];
    int maxDepth = 0;

    void dfs(
      List<int> pts,
      List<int> b,
      List<int> off,
      List<int> dice,
      List<BackgammonMove> path,
      Set<String> seenAtDepth,
    ) {
      if (off[currentPlayer] >= 15 || dice.isEmpty) {
        if (path.length >= maxDepth) {
          maxDepth = path.length;
          allLeafs.add(
            _TurnSequence(
              moves: List<BackgammonMove>.from(path),
              points: pts,
              bar: b,
              borneOff: off,
            ),
          );
        }
        return;
      }

      bool expanded = false;
      final triedDice = <int>{};
      for (int di = 0; di < dice.length; di++) {
        final d = dice[di];
        if (!triedDice.add(d)) continue;
        final candidates = _rawMovesForDie(pts, b, currentPlayer, d);
        for (final m in candidates) {
          final nextPts = List<int>.from(pts);
          final nextBar = List<int>.from(b);
          final nextOff = List<int>.from(off);
          _applyRawMove(nextPts, nextBar, nextOff, currentPlayer, m);
          final key = '${path.length}:${_stateKey(nextPts, nextBar, nextOff)}';
          if (path.isNotEmpty && !seenAtDepth.add(key)) {
            // Avoid redundant permutations of doubles/identical board paths after step 1.
            continue;
          }
          expanded = true;
          final nextDice = List<int>.from(dice)..removeAt(di);
          path.add(m);
          dfs(nextPts, nextBar, nextOff, nextDice, path, seenAtDepth);
          path.removeLast();
        }
      }

      if (!expanded && path.length >= maxDepth) {
        maxDepth = path.length;
        allLeafs.add(
          _TurnSequence(
            moves: List<BackgammonMove>.from(path),
            points: pts,
            bar: b,
            borneOff: off,
          ),
        );
      }
    }

    dfs(
      List<int>.from(points),
      List<int>.from(bar),
      List<int>.from(borneOff),
      List<int>.from(remainingDice),
      <BackgammonMove>[],
      <String>{},
    );

    final maximal = allLeafs
        .where((s) => s.moves.length == maxDepth && s.moves.isNotEmpty)
        .toList();
    if (maximal.isEmpty) return const <_TurnSequence>[];

    // Official rule: if only 1 of 2 distinct dice can be played, must play higher.
    if (maxDepth == 1 && remainingDice.toSet().length == 2) {
      final higher = math.max(remainingDice[0], remainingDice[1]);
      final higherSeqs =
          maximal.where((s) => s.moves.first.die == higher).toList();
      if (higherSeqs.isNotEmpty) return higherSeqs;
    }
    return maximal;
  }

  /// All legal single moves right now obeying max-dice and higher-die rules.
  List<BackgammonMove> legalMovesNow() {
    final seqs = _generateValidTurnSequences();
    final unique = <BackgammonMove>{};
    for (final s in seqs) {
      unique.add(s.moves.first);
    }
    return unique.toList();
  }

  void _pushUndo() {
    _undoStack.add(toJson());
    if (_undoStack.length > 50) _undoStack.removeAt(0);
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

  /// Rolls two dice for [currentPlayer]. Returns false if already rolled.
  bool rollDice() {
    if (isFinished || hasRolled) return false;
    _pushUndo();
    final d1 = _rng.nextInt(6) + 1;
    final d2 = _rng.nextInt(6) + 1;
    diceRoll = <int>[d1, d2];
    remainingDice = d1 == d2 ? <int>[d1, d1, d1, d1] : <int>[d1, d2];
    hasRolled = true;
    lastTurnNotice = null;
    lastMovedTo = null;

    if (legalMovesNow().isEmpty) {
      final rolledName =
          ArcadeColors.playerName(currentPlayer, isBot: vsBot);
      lastTurnNotice = '$rolledName rolled $d1-$d2 · No legal moves (Turn passed)';
      _endTurn();
    }
    return true;
  }

  bool applyMove(BackgammonMove move) {
    if (isFinished || !hasRolled) return false;
    final legal = legalMovesNow();
    if (!legal.contains(move)) return false;

    _pushUndo();
    _applyRawMove(points, bar, borneOff, currentPlayer, move);
    remainingDice.remove(move.die);
    moveCount++;
    lastMovedTo = move.to;
    lastTurnNotice = null;

    if (borneOff[currentPlayer] >= 15) {
      isFinished = true;
      winnerIndex = currentPlayer;
      remainingDice.clear();
      return true;
    }

    if (remainingDice.isEmpty || legalMovesNow().isEmpty) {
      if (remainingDice.isNotEmpty) {
        lastTurnNotice = 'Remaining die blocked · Turn passed';
      }
      _endTurn();
    }
    return true;
  }

  void _endTurn() {
    currentPlayer = 1 - currentPlayer;
    hasRolled = false;
    remainingDice.clear();
  }

  /// Chooses a complete move sequence for Bot based on [difficulty].
  List<BackgammonMove> chooseBotSequence(BotDifficulty difficulty) {
    final seqs = _generateValidTurnSequences();
    if (seqs.isEmpty) return const <BackgammonMove>[];

    if (difficulty == BotDifficulty.easy) {
      return seqs[_rng.nextInt(seqs.length)].moves;
    }

    double bestScore = -1e9;
    final best = <_TurnSequence>[];
    for (final seq in seqs) {
      final score = difficulty == BotDifficulty.hard
          ? _evaluateHard(seq.points, seq.bar, seq.borneOff, currentPlayer)
          : _evaluateSuperHard(seq.points, seq.bar, seq.borneOff, currentPlayer);
      if (score > bestScore + 1e-6) {
        bestScore = score;
        best
          ..clear()
          ..add(seq);
      } else if ((score - bestScore).abs() <= 1e-6) {
        best.add(seq);
      }
    }
    return best[_rng.nextInt(best.length)].moves;
  }

  double _evaluateHard(
    List<int> pts,
    List<int> b,
    List<int> off,
    int player,
  ) {
    final enemy = 1 - player;
    double score = off[player] * 55.0 - off[enemy] * 55.0;
    score += b[enemy] * 42.0 - b[player] * 48.0;

    int myPip = b[player] * 25;
    for (int i = 0; i < 24; i++) {
      final cnt = player == 0 ? pts[i] : -pts[i];
      if (cnt > 0) {
        final dist = player == 0 ? (i + 1) : (24 - i);
        myPip += cnt * dist;
        if (cnt >= 2) {
          score += 16.0;
          final inHome = player == 0 ? i <= 5 : i >= 18;
          if (inHome) score += 10.0;
        } else if (cnt == 1) {
          score -= 18.0;
        }
      }
    }
    score -= myPip * 0.65;
    return score;
  }

  double _evaluateSuperHard(
    List<int> pts,
    List<int> b,
    List<int> off,
    int player,
  ) {
    final enemy = 1 - player;
    int myPip = b[player] * 25;
    int enemyPip = b[enemy] * 25;
    int furthestBackMine = -1;
    int furthestFrontEnemy = -1;

    for (int i = 0; i < 24; i++) {
      final v = pts[i];
      if ((player == 0 && v > 0) || (player == 1 && v < 0)) {
        final cnt = v.abs();
        final dist = player == 0 ? (i + 1) : (24 - i);
        myPip += cnt * dist;
        if (dist > furthestBackMine) furthestBackMine = dist;
      }
      if ((player == 0 && v < 0) || (player == 1 && v > 0)) {
        final cnt = v.abs();
        final distFromMyGoal = player == 0 ? (i + 1) : (24 - i);
        final enemyDist = player == 0 ? (24 - i) : (i + 1);
        enemyPip += cnt * enemyDist;
        if (furthestFrontEnemy == -1 || distFromMyGoal < furthestFrontEnemy) {
          furthestFrontEnemy = distFromMyGoal;
        }
      }
    }

    final bool isContact = b[0] > 0 ||
        b[1] > 0 ||
        (furthestFrontEnemy != -1 && furthestBackMine > furthestFrontEnemy);

    double score = (enemyPip - myPip) * 1.45;
    score += off[player] * 68.0 - off[enemy] * 68.0;

    if (!isContact) {
      // Pure racing endgame: reward bearing off & evenly distributing home checkers.
      for (int i = 0; i < 24; i++) {
        final cnt = player == 0 ? pts[i] : -pts[i];
        if (cnt > 2) score -= (cnt - 2) * 3.5;
      }
      return score;
    }

    // Contact evaluation: primes, home fortress, anchors, blot exposure.
    score += b[enemy] * 48.0 - b[player] * 56.0;

    int primeRun = 0;
    int maxPrime = 0;
    int homeMade = 0;

    for (int i = 0; i < 24; i++) {
      final cnt = player == 0 ? pts[i] : -pts[i];
      final inHome = player == 0 ? i <= 5 : i >= 18;
      final inEnemyHome = player == 0 ? i >= 18 : i <= 5;

      if (cnt >= 2) {
        primeRun++;
        if (primeRun > maxPrime) maxPrime = primeRun;
        score += 14.0;
        if (inHome) {
          homeMade++;
          score += 14.0;
        }
        if (inEnemyHome) {
          score += 20.0; // Anchor safety
        }
        if (cnt > 4) {
          score -= (cnt - 4) * 5.0; // Avoid dead candlestick stacks
        }
      } else {
        primeRun = 0;
        if (cnt == 1) {
          final danger = _blotHitOdds(pts, b, player, i);
          final valueAtRisk = (player == 0 ? (24 - i) : (i + 1)) * 0.7 + 10.0;
          score -= danger * valueAtRisk * 1.4;
        }
      }
    }

    if (maxPrime >= 2) {
      score += maxPrime * maxPrime * 7.5;
    }
    if (b[enemy] > 0) {
      score += homeMade * 9.0;
    }
    return score;
  }

  /// Estimates probability (0..1) that enemy can hit a blot at [pointIdx].
  double _blotHitOdds(List<int> pts, List<int> b, int player, int pointIdx) {
    final enemy = 1 - player;
    int directShots = 0;
    final dirToMe = enemy == 0 ? -1 : 1;

    if (b[enemy] > 0) {
      final barDist = enemy == 0 ? (24 - pointIdx) : (pointIdx + 1);
      if (barDist >= 1 && barDist <= 6) {
        return 11.0 / 36.0;
      }
      return 0.0;
    }

    for (int d = 1; d <= 6; d++) {
      final src = pointIdx - dirToMe * d;
      if (src >= 0 && src < 24) {
        final hasEnemy = enemy == 0 ? pts[src] > 0 : pts[src] < 0;
        if (hasEnemy) directShots++;
      }
    }
    if (directShots == 0) return 0.02;
    // Approximate out of 36 rolls (11 ways per single die number minus overlaps).
    return (directShots * 11.0 / 36.0).clamp(0.0, 0.92);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'points': points,
        'bar': bar,
        'borneOff': borneOff,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'hasRolled': hasRolled,
        'diceRoll': diceRoll,
        'remainingDice': remainingDice,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastTurnNotice': lastTurnNotice,
        'lastMovedTo': lastMovedTo,
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawPts = json['points'];
    if (rawPts is List && rawPts.length == 24) {
      points = rawPts.map((e) => (e as num).toInt()).toList();
    }
    final rawBar = json['bar'];
    if (rawBar is List && rawBar.length == 2) {
      bar = rawBar.map((e) => (e as num).toInt()).toList();
    }
    final rawOff = json['borneOff'];
    if (rawOff is List && rawOff.length == 2) {
      borneOff = rawOff.map((e) => (e as num).toInt()).toList();
    }
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    hasRolled = (json['hasRolled'] as bool?) ?? false;
    final rawDice = json['diceRoll'];
    diceRoll = rawDice is List
        ? rawDice.map((e) => (e as num).toInt()).toList()
        : <int>[];
    final rawRem = json['remainingDice'];
    remainingDice = rawRem is List
        ? rawRem.map((e) => (e as num).toInt()).toList()
        : <int>[];
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    lastTurnNotice = json['lastTurnNotice'] as String?;
    lastMovedTo = (json['lastMovedTo'] as num?)?.toInt();
  }

  static BackgammonEngine fromJson(Map<String, dynamic> json) {
    final engine = BackgammonEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive Backgammon game screen.
class BackgammonScreen extends StatefulWidget {
  const BackgammonScreen({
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
  State<BackgammonScreen> createState() => _BackgammonScreenState();
}

class _BackgammonScreenState extends State<BackgammonScreen> {
  late BackgammonEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int? _selectedFrom;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.backgammon);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = BackgammonEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.backgammon);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = BackgammonEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'bg_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeAutoSelectBar();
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

  void _maybeAutoSelectBar() {
    if (!_engine.isFinished &&
        _engine.hasRolled &&
        _engine.bar[_engine.currentPlayer] > 0 &&
        !(_engine.vsBot && _engine.currentPlayer == 1)) {
      _selectedFrom = BackgammonSpot.bar;
    }
  }

  Future<void> _persistState() async {
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.backgammon,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.borneOff),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) {
        setState(() => _isNewHighScore = isNew);
      }
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.backgammon,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: List<int>.from(_engine.borneOff),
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
    if (!_engine.vsBot || _engine.isFinished || _engine.currentPlayer != 1) {
      return;
    }

    if (!_engine.hasRolled) {
      _botTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) {
          return;
        }
        _engine.rollDice();
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        setState(() => _selectedFrom = null);
        _persistState();
        _maybeTriggerBot();
      });
      return;
    }

    // Play bot sequence one checker at a time for visual clarity.
    _botTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted ||
          _engine.isFinished ||
          _engine.currentPlayer != 1 ||
          !_engine.hasRolled) {
        return;
      }
      final seq = _engine.chooseBotSequence(_difficulty);
      if (seq.isNotEmpty) {
        _executeSingleMove(seq.first);
      }
    });
  }

  void _handleRollDice() {
    if (_engine.isFinished || _engine.hasRolled) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;
    if (_engine.rollDice()) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
      setState(() {
        _selectedFrom = null;
        _maybeAutoSelectBar();
      });
      _persistState();
      _maybeTriggerBot();
    }
  }

  Future<void> _executeSingleMove(BackgammonMove move) async {
    if (!_engine.applyMove(move)) return;

    if (move.to == BackgammonSpot.bearOff) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else if (move.isHit) {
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
      _selectedFrom = null;
      _maybeAutoSelectBar();
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });
    await _persistState();
    _maybeTriggerBot();
  }

  void _handleSpotTap(int spot) {
    if (_engine.isFinished || !_engine.hasRolled) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    final legal = _engine.legalMovesNow();
    if (_selectedFrom != null) {
      final matching = legal.where(
        (m) => m.from == _selectedFrom && m.to == spot,
      );
      if (matching.isNotEmpty) {
        // If multiple dice hit same destination, pick smallest matching die.
        final sorted = matching.toList()
          ..sort((a, b) => a.die.compareTo(b.die));
        _executeSingleMove(sorted.first);
        return;
      }
      if (_selectedFrom == spot && _engine.bar[_engine.currentPlayer] == 0) {
        setState(() => _selectedFrom = null);
        return;
      }
    }

    final fromMoves = legal.where((m) => m.from == spot).toList();
    if (fromMoves.isNotEmpty) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() => _selectedFrom = spot);
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo(toHumanTurn: _engine.vsBot)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _selectedFrom = null;
        _maybeAutoSelectBar();
      });
      _persistState();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'bg_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedFrom = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _persistState();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.backgammon);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final legal = (!isBotTurn && _engine.hasRolled)
        ? _engine.legalMovesNow()
        : const <BackgammonMove>[];
    final validSources = legal.map((m) => m.from).toSet();
    final Map<int, int> targetDice = <int, int>{};
    if (_selectedFrom != null) {
      for (final m in legal) {
        if (m.from == _selectedFrom) {
          targetDice[m.to] = m.die;
        }
      }
    }

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = !_engine.hasRolled
          ? 'Bot (${_difficulty.label}) is rolling dice...'
          : 'Bot (${_difficulty.label}) is moving checkers...';
    } else if (!_engine.hasRolled) {
      status = _engine.lastTurnNotice ?? 'Tap ROLL DICE to start your turn';
    } else if (_engine.bar[_engine.currentPlayer] > 0) {
      status = 'CHECKER ON BAR! Re-enter into enemy home board first';
    } else if (_selectedFrom == null) {
      status = 'Tap a highlighted checker stack to move';
    } else {
      status = 'Tap a glowing triangle${targetDice.containsKey(BackgammonSpot.bearOff) ? " or Bear-Off tray" : ""}';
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
      scores: List<int>.from(_engine.borneOff),
      vsBot: _engine.vsBot,
      scoreUnit: '/15',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Backgammon match ended in a draw!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} bore off all 15 checkers in ${_engine.moveCount} moves!',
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
          const controlHeight = 56.0;
          final availH = math.max(180.0, constraints.maxHeight - controlHeight - 10);
          final availW = constraints.maxWidth;
          // Slightly wider than tall feels authentic for Backgammon.
          double boardW = availW;
          double boardH = boardW / 1.18;
          if (boardH > availH) {
            boardH = availH;
            boardW = math.min(availW, boardH * 1.24);
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: boardW,
                height: boardH,
                child: _BackgammonBoard(
                  engine: _engine,
                  selectedFrom: _selectedFrom,
                  validSources: validSources,
                  targetDice: targetDice,
                  activeColor: activeColor,
                  onTapSpot: _handleSpotTap,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: boardW,
                height: controlHeight,
                child: _BackgammonDiceBar(
                  engine: _engine,
                  isBotTurn: isBotTurn,
                  activeColor: activeColor,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onRoll: _handleRollDice,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BackgammonBoard extends StatelessWidget {
  const _BackgammonBoard({
    required this.engine,
    required this.selectedFrom,
    required this.validSources,
    required this.targetDice,
    required this.activeColor,
    required this.onTapSpot,
  });

  final BackgammonEngine engine;
  final int? selectedFrom;
  final Set<int> validSources;
  final Map<int, int> targetDice;
  final Color activeColor;
  final ValueChanged<int> onTapSpot;

  @override
  Widget build(BuildContext context) {
    // Top points left-to-right: 12..17 | BAR | 18..23 | P1 Home Tray
    // Bottom points left-to-right: 11..6 | BAR | 5..0  | P0 Home Tray
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: ArcadeColors.bgBoard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: activeColor.withValues(alpha: 0.55),
          width: 2,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: activeColor.withValues(alpha: 0.14),
            blurRadius: 22,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: _BackgammonBgPainter(),
          child: Row(
            children: <Widget>[
              // Left quadrant (points 12..17 top, 11..6 bottom)
              Expanded(
                flex: 6,
                child: Column(
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: List<Widget>.generate(6, (i) {
                          final idx = 12 + i;
                          return Expanded(
                            child: _PointColumn(
                              pointIndex: idx,
                              isTop: true,
                              count: engine.points[idx],
                              isSelected: selectedFrom == idx,
                              canSelect: validSources.contains(idx),
                              targetDie: targetDice[idx],
                              isLastMoved: engine.lastMovedTo == idx,
                              activeColor: activeColor,
                              onTap: () => onTapSpot(idx),
                            ),
                          );
                        }),
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: List<Widget>.generate(6, (i) {
                          final idx = 11 - i;
                          return Expanded(
                            child: _PointColumn(
                              pointIndex: idx,
                              isTop: false,
                              count: engine.points[idx],
                              isSelected: selectedFrom == idx,
                              canSelect: validSources.contains(idx),
                              targetDie: targetDice[idx],
                              isLastMoved: engine.lastMovedTo == idx,
                              activeColor: activeColor,
                              onTap: () => onTapSpot(idx),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              // Center Bar
              Expanded(
                flex: 1,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTapSpot(BackgammonSpot.bar),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0F1D),
                      border: Border.symmetric(
                        vertical: BorderSide(
                          color: selectedFrom == BackgammonSpot.bar
                              ? Colors.white
                              : ArcadeColors.borderSubtle,
                          width: selectedFrom == BackgammonSpot.bar ? 2 : 1,
                        ),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: <Widget>[
                        _BarCounter(
                          player: 1,
                          count: engine.bar[1],
                          isActive: engine.currentPlayer == 1 &&
                              validSources.contains(BackgammonSpot.bar),
                        ),
                        const Text(
                          'BAR',
                          style: TextStyle(
                            color: ArcadeColors.textMuted,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        _BarCounter(
                          player: 0,
                          count: engine.bar[0],
                          isActive: engine.currentPlayer == 0 &&
                              validSources.contains(BackgammonSpot.bar),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Right quadrant (points 18..23 top, 5..0 bottom)
              Expanded(
                flex: 6,
                child: Column(
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: List<Widget>.generate(6, (i) {
                          final idx = 18 + i;
                          return Expanded(
                            child: _PointColumn(
                              pointIndex: idx,
                              isTop: true,
                              count: engine.points[idx],
                              isSelected: selectedFrom == idx,
                              canSelect: validSources.contains(idx),
                              targetDie: targetDice[idx],
                              isLastMoved: engine.lastMovedTo == idx,
                              activeColor: activeColor,
                              onTap: () => onTapSpot(idx),
                            ),
                          );
                        }),
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: List<Widget>.generate(6, (i) {
                          final idx = 5 - i;
                          return Expanded(
                            child: _PointColumn(
                              pointIndex: idx,
                              isTop: false,
                              count: engine.points[idx],
                              isSelected: selectedFrom == idx,
                              canSelect: validSources.contains(idx),
                              targetDie: targetDice[idx],
                              isLastMoved: engine.lastMovedTo == idx,
                              activeColor: activeColor,
                              onTap: () => onTapSpot(idx),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              // Rightmost Bear-Off Trays (Top: P1, Bottom: P0)
              Expanded(
                flex: 1,
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF0A0F1C),
                    border: Border(
                      left: BorderSide(color: ArcadeColors.borderSubtle),
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Expanded(
                        child: _BearOffTray(
                          player: 1,
                          count: engine.borneOff[1],
                          targetDie: engine.currentPlayer == 1
                              ? targetDice[BackgammonSpot.bearOff]
                              : null,
                          onTap: () => onTapSpot(BackgammonSpot.bearOff),
                        ),
                      ),
                      const Divider(height: 1, color: ArcadeColors.borderSubtle),
                      Expanded(
                        child: _BearOffTray(
                          player: 0,
                          count: engine.borneOff[0],
                          targetDie: engine.currentPlayer == 0
                              ? targetDice[BackgammonSpot.bearOff]
                              : null,
                          onTap: () => onTapSpot(BackgammonSpot.bearOff),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackgammonBgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFF0E1526);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final midPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      midPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PointColumn extends StatelessWidget {
  const _PointColumn({
    required this.pointIndex,
    required this.isTop,
    required this.count,
    required this.isSelected,
    required this.canSelect,
    required this.targetDie,
    required this.isLastMoved,
    required this.activeColor,
    required this.onTap,
  });

  final int pointIndex;
  final bool isTop;
  final int count;
  final bool isSelected;
  final bool canSelect;
  final int? targetDie;
  final bool isLastMoved;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final int absCount = count.abs();
    final int? owner = count == 0 ? null : (count > 0 ? 0 : 1);
    final bool isTarget = targetDie != null;
    final bool isEven = pointIndex.isEven;
    final triColor = isTarget
        ? activeColor.withValues(alpha: 0.34)
        : isEven
            ? const Color(0xFF1A2540)
            : const Color(0xFF121A2E);
    final triBorder = isSelected
        ? Colors.white
        : isTarget
            ? activeColor
            : isLastMoved
                ? Colors.white.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.08);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: CustomPaint(
        painter: _TrianglePainter(
          isTop: isTop,
          fillColor: triColor,
          strokeColor: triBorder,
          strokeWidth: (isSelected || isTarget) ? 1.8 : 0.9,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final discSize = math.min(box.maxWidth * 0.78, box.maxHeight * 0.19);
            final visible = math.min(absCount, 5);
            final children = <Widget>[];
            for (int i = 0; i < visible; i++) {
              final showBadge = absCount > 5 && i == visible - 1;
              final isTopDisc = i == visible - 1;
              children.add(
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 0.8),
                  child: _CheckerPiece(
                    size: discSize,
                    color: ArcadeColors.playerColor(owner!),
                    isHighlighted: isTopDisc && (isSelected || canSelect),
                    isSelected: isTopDisc && isSelected,
                    badge: showBadge ? '$absCount' : null,
                  ),
                ),
              );
            }
            if (isTarget) {
              children.add(
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: activeColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$targetDie',
                    style: const TextStyle(
                      color: ArcadeColors.bgDeep,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                mainAxisAlignment:
                    isTop ? MainAxisAlignment.start : MainAxisAlignment.end,
                children: isTop ? children : children.reversed.toList(),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter({
    required this.isTop,
    required this.fillColor,
    required this.strokeColor,
    required this.strokeWidth,
  });

  final bool isTop;
  final Color fillColor;
  final Color strokeColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (isTop) {
      path.moveTo(1.5, 0);
      path.lineTo(size.width - 1.5, 0);
      path.lineTo(size.width / 2, size.height * 0.86);
      path.close();
    } else {
      path.moveTo(1.5, size.height);
      path.lineTo(size.width - 1.5, size.height);
      path.lineTo(size.width / 2, size.height * 0.14);
      path.close();
    }
    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _TrianglePainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _CheckerPiece extends StatelessWidget {
  const _CheckerPiece({
    required this.size,
    required this.color,
    required this.isHighlighted,
    required this.isSelected,
    this.badge,
  });

  final double size;
  final Color color;
  final bool isHighlighted;
  final bool isSelected;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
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
              : isHighlighted
                  ? Colors.white.withValues(alpha: 0.78)
                  : Colors.black.withValues(alpha: 0.35),
          width: isSelected ? 2.0 : (isHighlighted ? 1.4 : 0.8),
        ),
        boxShadow: isHighlighted
            ? <BoxShadow>[
                BoxShadow(
                  color: color.withValues(alpha: 0.65),
                  blurRadius: 6,
                ),
              ]
            : null,
      ),
      child: badge != null
          ? Text(
              badge!,
              style: TextStyle(
                color: ArcadeColors.bgDeep,
                fontSize: math.max(8.5, size * 0.48),
                fontWeight: FontWeight.w900,
              ),
            )
          : null,
    );
  }
}

class _BarCounter extends StatelessWidget {
  const _BarCounter({
    required this.player,
    required this.count,
    required this.isActive,
  });

  final int player;
  final int count;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) {
      return const SizedBox(height: 22);
    }
    final color = ArcadeColors.playerColor(player);
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: isActive ? Colors.white : Colors.white.withValues(alpha: 0.4),
          width: isActive ? 2 : 1,
        ),
        boxShadow: isActive
            ? <BoxShadow>[BoxShadow(color: color, blurRadius: 8)]
            : null,
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: ArcadeColors.bgDeep,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _BearOffTray extends StatelessWidget {
  const _BearOffTray({
    required this.player,
    required this.count,
    required this.targetDie,
    required this.onTap,
  });

  final int player;
  final int count;
  final int? targetDie;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = ArcadeColors.playerColor(player);
    final isTarget = targetDie != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        decoration: BoxDecoration(
          color: isTarget ? color.withValues(alpha: 0.25) : Colors.transparent,
          border: isTarget ? Border.all(color: color, width: 1.6) : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(
                  math.min(count, 15),
                  (i) => Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 0.6),
                      width: 14,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (isTarget)
              Container(
                margin: const EdgeInsets.only(top: 2),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '$targetDie',
                  style: const TextStyle(
                    color: ArcadeColors.bgDeep,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BackgammonDiceBar extends StatelessWidget {
  const _BackgammonDiceBar({
    required this.engine,
    required this.isBotTurn,
    required this.activeColor,
    required this.hapticsEnabled,
    required this.onRoll,
  });

  final BackgammonEngine engine;
  final bool isBotTurn;
  final Color activeColor;
  final bool hapticsEnabled;
  final VoidCallback onRoll;

  @override
  Widget build(BuildContext context) {
    final p0Pip = engine.pipCount(0);
    final p1Pip = engine.pipCount(1);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'P1 Pip: $p0Pip',
                style: TextStyle(
                  color: ArcadeColors.playerColor(0),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'P2 Pip: $p1Pip',
                style: TextStyle(
                  color: ArcadeColors.playerColor(1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const Spacer(),
          if (engine.diceRoll.isNotEmpty) ...<Widget>[
            _DiceCluster(
              diceRoll: engine.diceRoll,
              remainingDice: engine.remainingDice,
              color: activeColor,
            ),
            const SizedBox(width: 10),
          ],
          if (!engine.hasRolled && !engine.isFinished && !isBotTurn)
            ArcadeButton(
              label: 'ROLL DICE',
              icon: Icons.casino_rounded,
              color: activeColor,
              compact: true,
              hapticsEnabled: hapticsEnabled,
              onPressed: onRoll,
            )
          else if (engine.hasRolled && !engine.isFinished)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: activeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: activeColor.withValues(alpha: 0.4)),
              ),
              child: Text(
                '${engine.remainingDice.length} move${engine.remainingDice.length == 1 ? "" : "s"} left',
                style: TextStyle(
                  color: activeColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DiceCluster extends StatelessWidget {
  const _DiceCluster({
    required this.diceRoll,
    required this.remainingDice,
    required this.color,
  });

  final List<int> diceRoll;
  final List<int> remainingDice;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final bool isDouble = diceRoll.length == 2 && diceRoll[0] == diceRoll[1];
    final List<int> displayDice = isDouble
        ? List<int>.filled(4, diceRoll[0])
        : diceRoll;
    final remCopy = List<int>.from(remainingDice);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: displayDice.map((d) {
        final bool available = remCopy.remove(d);
        return Container(
          margin: const EdgeInsets.only(right: 5),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: available
                ? color.withValues(alpha: 0.22)
                : ArcadeColors.bgElevated.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: available ? color : ArcadeColors.borderSubtle,
              width: available ? 1.6 : 1,
            ),
          ),
          child: Text(
            '$d',
            style: TextStyle(
              color: available ? ArcadeColors.textPrimary : ArcadeColors.textMuted,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      }).toList(),
    );
  }
}
