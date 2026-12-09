import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

class SeegaMove {
  const SeegaMove({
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

/// Pure Dart engine & 3-tier AI for 5×5 Egyptian Seega.
class SeegaEngine {
  SeegaEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 5;
  static const int centerRow = 2;
  static const int centerCol = 2;

  bool vsBot;
  late List<List<int?>> board;
  late List<int> toPlace;
  late List<int> captured;
  int placementsLeftThisTurn = 2;
  int currentPlayer = 0;
  int moveCount = 0;
  int quietMoves = 0;
  bool isFinished = false;
  int? winnerIndex;
  math.Point<int>? lastTarget;
  String? turnNotice;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;
  bool get isPlacementPhase => toPlace[0] > 0 || toPlace[1] > 0;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int?>>.generate(
      size,
      (_) => List<int?>.filled(size, null),
    );
    toPlace = <int>[12, 12];
    captured = <int>[0, 0];
    placementsLeftThisTurn = 2;
    currentPlayer = 0;
    moveCount = 0;
    quietMoves = 0;
    isFinished = false;
    winnerIndex = null;
    lastTarget = null;
    turnNotice = null;
    _undoStack.clear();
  }

  static bool isCenter(int r, int c) => r == centerRow && c == centerCol;

  int _pieceCount(int player, [List<List<int?>>? customBoard]) {
    final b = customBoard ?? board;
    int n = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] == player) n++;
      }
    }
    return n;
  }

  List<math.Point<int>> legalPlacements() {
    if (isFinished || !isPlacementPhase) return const <math.Point<int>>[];
    final out = <math.Point<int>>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (!isCenter(r, c) && board[r][c] == null) {
          out.add(math.Point<int>(r, c));
        }
      }
    }
    return out;
  }

  List<SeegaMove> legalSlidesFor(int player, [List<List<int?>>? customBoard]) {
    final b = customBoard ?? board;
    final out = <SeegaMove>[];
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] != player) continue;
        for (final d in dirs) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (nr >= 0 && nr < size && nc >= 0 && nc < size && b[nr][nc] == null) {
            out.add(SeegaMove(fromRow: r, fromCol: c, toRow: nr, toCol: nc));
          }
        }
      }
    }
    return out;
  }

  List<SeegaMove> legalSlidesFrom(int r, int c) {
    if (isFinished || isPlacementPhase) return const <SeegaMove>[];
    return legalSlidesFor(currentPlayer)
        .where((m) => m.fromRow == r && m.fromCol == c)
        .toList();
  }

  void _pushUndo() {
    _undoStack.add(toJson());
    if (_undoStack.length > 80) _undoStack.removeAt(0);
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

  bool placePiece(int r, int c) {
    if (isFinished || !isPlacementPhase) return false;
    if (isCenter(r, c) || board[r][c] != null) return false;
    if (toPlace[currentPlayer] <= 0) return false;

    _pushUndo();
    board[r][c] = currentPlayer;
    toPlace[currentPlayer]--;
    placementsLeftThisTurn--;
    lastTarget = math.Point<int>(r, c);
    moveCount++;
    turnNotice = null;

    if (!isPlacementPhase) {
      // Transition to Phase 2: P1 gets first slide to balance P0 placing first.
      currentPlayer = 1;
      placementsLeftThisTurn = 0;
      if (legalSlidesFor(1).isEmpty) {
        currentPlayer = 0;
        turnNotice = 'P2 blocked · P1 starts Phase 2!';
      }
      return true;
    }

    if (placementsLeftThisTurn <= 0 || toPlace[currentPlayer] <= 0) {
      currentPlayer = 1 - currentPlayer;
      placementsLeftThisTurn = math.min(2, toPlace[currentPlayer]);
    }
    return true;
  }

  int _resolveSandwiches(
    List<List<int?>> b,
    int movedR,
    int movedC,
    int player,
  ) {
    final enemy = 1 - player;
    int capCount = 0;
    const dirs = <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ];
    for (final d in dirs) {
      final nr = movedR + d[0];
      final nc = movedC + d[1];
      final ar = movedR + d[0] * 2;
      final ac = movedC + d[1] * 2;
      if (ar < 0 || ar >= size || ac < 0 || ac >= size) continue;
      if (b[nr][nc] == enemy && !isCenter(nr, nc) && b[ar][ac] == player) {
        b[nr][nc] = null;
        capCount++;
      }
    }
    return capCount;
  }

  /// Applies a Phase-2 orthogonal slide. Returns captures count, or -1 if invalid.
  int applySlide(SeegaMove move) {
    if (isFinished || isPlacementPhase) return -1;
    if (board[move.fromRow][move.fromCol] != currentPlayer) return -1;
    if (board[move.toRow][move.toCol] != null) return -1;
    if ((move.fromRow - move.toRow).abs() + (move.fromCol - move.toCol).abs() != 1) {
      return -1;
    }

    _pushUndo();
    board[move.fromRow][move.fromCol] = null;
    board[move.toRow][move.toCol] = currentPlayer;
    lastTarget = math.Point<int>(move.toRow, move.toCol);
    moveCount++;
    turnNotice = null;

    final caps = _resolveSandwiches(board, move.toRow, move.toCol, currentPlayer);
    captured[currentPlayer] += caps;
    if (caps > 0) {
      quietMoves = 0;
    } else {
      quietMoves++;
    }

    final enemy = 1 - currentPlayer;
    if (_pieceCount(enemy) < 2) {
      isFinished = true;
      winnerIndex = currentPlayer;
      return caps;
    }

    if (quietMoves >= 60) {
      isFinished = true;
      final p0 = _pieceCount(0);
      final p1 = _pieceCount(1);
      winnerIndex = p0 == p1 ? null : (p0 > p1 ? 0 : 1);
      return caps;
    }

    if (legalSlidesFor(enemy).isNotEmpty) {
      currentPlayer = enemy;
    } else if (legalSlidesFor(currentPlayer).isNotEmpty) {
      turnNotice = '${ArcadeColors.playerName(enemy, isBot: vsBot)} has no slide · Go again!';
    } else {
      isFinished = true;
      final p0 = _pieceCount(0);
      final p1 = _pieceCount(1);
      winnerIndex = p0 == p1 ? null : (p0 > p1 ? 0 : 1);
    }
    return caps;
  }

  /// Picks one placement cell for Bot during Phase 1.
  math.Point<int>? chooseBotPlacement(BotDifficulty difficulty) {
    final spots = legalPlacements();
    if (spots.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      return spots[rng.nextInt(spots.length)];
    }

    double bestScore = -1e9;
    final best = <math.Point<int>>[];
    for (final s in spots) {
      board[s.x][s.y] = currentPlayer;
      final score = difficulty == BotDifficulty.hard
          ? _scorePlacementHard(s.x, s.y, currentPlayer)
          : _scorePlacementSuperHard(currentPlayer);
      board[s.x][s.y] = null;
      if (score > bestScore + 1e-6) {
        bestScore = score;
        best
          ..clear()
          ..add(s);
      } else if ((score - bestScore).abs() <= 1e-6) {
        best.add(s);
      }
    }
    return best[rng.nextInt(best.length)];
  }

  double _scorePlacementHard(int r, int c, int player) {
    final distCenter = (r - 2).abs() + (c - 2).abs();
    double score = (4 - distCenter) * 8.0;
    if (distCenter == 1) score += 16.0; // Orthogonal center neighbors
    return score;
  }

  double _scorePlacementSuperHard(int player) {
    final enemy = 1 - player;
    double score = 0;
    const cross = <List<int>>[
      <int>[1, 2],
      <int>[3, 2],
      <int>[2, 1],
      <int>[2, 3],
    ];
    for (final p in cross) {
      if (board[p[0]][p[1]] == player) score += 24;
      if (board[p[0]][p[1]] == enemy) score -= 18;
    }
    // Reward pre-aligned sandwich anchors (my piece at dist 2 from mine).
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == player) {
          if (r + 2 < size && board[r + 2][c] == player) score += 10;
          if (c + 2 < size && board[r][c + 2] == player) score += 10;
        }
      }
    }
    return score;
  }

  /// Picks one Phase-2 slide for Bot.
  SeegaMove? chooseBotSlide(BotDifficulty difficulty) {
    final moves = legalSlidesFor(currentPlayer);
    if (moves.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      return moves[rng.nextInt(moves.length)];
    }

    final int depth = difficulty == BotDifficulty.hard ? 1 : 3;
    int bestScore = -999999;
    final best = <SeegaMove>[];
    int alpha = -999999;
    const int beta = 999999;

    for (final m in moves) {
      final copy = _copyBoard(board);
      copy[m.fromRow][m.fromCol] = null;
      copy[m.toRow][m.toCol] = currentPlayer;
      _resolveSandwiches(copy, m.toRow, m.toCol, currentPlayer);

      final score = depth == 1
          ? _evaluatePhase2(copy, currentPlayer)
          : -_alphaBeta(copy, 1 - currentPlayer, depth - 1, -beta, -alpha);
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

  List<List<int?>> _copyBoard(List<List<int?>> src) =>
      List<List<int?>>.generate(size, (r) => List<int?>.from(src[r]));

  int _alphaBeta(
    List<List<int?>> b,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    final enemy = 1 - player;
    if (_pieceCount(player, b) < 2) return -40000 - depth * 50;
    if (_pieceCount(enemy, b) < 2) return 40000 + depth * 50;

    final moves = legalSlidesFor(player, b);
    if (moves.isEmpty) {
      // Turn skips if enemy can move.
      return depth <= 0
          ? _evaluatePhase2(b, player)
          : -_alphaBeta(b, enemy, depth - 1, -beta, -alpha);
    }
    if (depth <= 0) return _evaluatePhase2(b, player);

    int best = -999999;
    for (final m in moves) {
      final copy = _copyBoard(b);
      copy[m.fromRow][m.fromCol] = null;
      copy[m.toRow][m.toCol] = player;
      _resolveSandwiches(copy, m.toRow, m.toCol, player);
      final val = -_alphaBeta(copy, enemy, depth - 1, -beta, -alpha);
      if (val > best) best = val;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _evaluatePhase2(List<List<int?>> b, int player) {
    final enemy = 1 - player;
    final myCount = _pieceCount(player, b);
    final enemyCount = _pieceCount(enemy, b);
    if (enemyCount < 2) return 40000;
    if (myCount < 2) return -40000;

    final myMob = legalSlidesFor(player, b).length;
    final enemyMob = legalSlidesFor(enemy, b).length;

    int centerBonus = 0;
    if (b[centerRow][centerCol] == player) centerBonus = 24;
    if (b[centerRow][centerCol] == enemy) centerBonus = -24;

    return (myCount - enemyCount) * 130 +
        (myMob - enemyMob) * 10 +
        centerBonus;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'board': board,
        'toPlace': toPlace,
        'captured': captured,
        'placementsLeftThisTurn': placementsLeftThisTurn,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'quietMoves': quietMoves,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastTarget':
            lastTarget == null ? null : <int>[lastTarget!.x, lastTarget!.y],
        'turnNotice': turnNotice,
      };

  void _applySnapshot(Map<String, dynamic> json) {
    vsBot = (json['vsBot'] as bool?) ?? vsBot;
    final rawBoard = json['board'];
    if (rawBoard is List && rawBoard.length == size) {
      board = rawBoard
          .map(
            (row) => (row as List)
                .map((cell) => cell == null ? null : (cell as num).toInt())
                .toList(),
          )
          .toList();
    }
    final rawTp = json['toPlace'];
    if (rawTp is List && rawTp.length == 2) {
      toPlace = rawTp.map((e) => (e as num).toInt()).toList();
    }
    final rawCap = json['captured'];
    if (rawCap is List && rawCap.length == 2) {
      captured = rawCap.map((e) => (e as num).toInt()).toList();
    }
    placementsLeftThisTurn =
        ((json['placementsLeftThisTurn'] as num?) ?? 2).toInt();
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    quietMoves = ((json['quietMoves'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawLt = json['lastTarget'];
    lastTarget = (rawLt is List && rawLt.length == 2)
        ? math.Point<int>((rawLt[0] as num).toInt(), (rawLt[1] as num).toInt())
        : null;
    turnNotice = json['turnNotice'] as String?;
  }

  static SeegaEngine fromJson(Map<String, dynamic> json) {
    final engine = SeegaEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive 5×5 Egyptian Seega game screen.
class SeegaScreen extends StatefulWidget {
  const SeegaScreen({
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
  State<SeegaScreen> createState() => _SeegaScreenState();
}

class _SeegaScreenState extends State<SeegaScreen> {
  late SeegaEngine _engine;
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
    widget.cache.markGameOpened(GameId.seega);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = SeegaEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.seega);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = SeegaEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'seg_${DateTime.now().millisecondsSinceEpoch}';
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
        gameId: GameId.seega,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.captured),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.seega,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: List<int>.from(_engine.captured),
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

    _botTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) {
        return;
      }
      if (_engine.isPlacementPhase) {
        final pt = _engine.chooseBotPlacement(_difficulty);
        if (pt != null && _engine.placePiece(pt.x, pt.y)) {
          _afterAction(sound: ArcadeSfx.move);
        }
      } else {
        final move = _engine.chooseBotSlide(_difficulty);
        if (move != null) {
          final caps = _engine.applySlide(move);
          if (caps >= 0) {
            _afterAction(
              sound: caps > 0 ? ArcadeSfx.capture : ArcadeSfx.move,
            );
          }
        }
      }
    });
  }

  Future<void> _afterAction({required ArcadeSfx sound}) async {
    ArcadeAudioService.instance.playSfx(sound);
    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
    } else if (sound == ArcadeSfx.capture) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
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

    if (_engine.isPlacementPhase) {
      if (!SeegaEngine.isCenter(r, c) && _engine.board[r][c] == null) {
        if (_engine.placePiece(r, c)) {
          _afterAction(sound: ArcadeSfx.move);
        }
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      return;
    }

    // Phase 2: Orthogonal slide.
    if (_selected != null) {
      final slides = _engine.legalSlidesFrom(_selected!.x, _selected!.y);
      final match = slides.where((m) => m.toRow == r && m.toCol == c);
      if (match.isNotEmpty) {
        final caps = _engine.applySlide(match.first);
        if (caps >= 0) {
          _afterAction(sound: caps > 0 ? ArcadeSfx.capture : ArcadeSfx.move);
        }
        return;
      }
      if (_selected!.x == r && _selected!.y == c) {
        setState(() => _selected = null);
        return;
      }
    }

    if (_engine.board[r][c] == _engine.currentPlayer &&
        _engine.legalSlidesFrom(r, c).isNotEmpty) {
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
      _sessionId = 'seg_${DateTime.now().millisecondsSinceEpoch}';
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
    final meta = GameCatalog.byId(GameId.seega);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final targets = (!isBotTurn &&
            !_engine.isFinished &&
            !_engine.isPlacementPhase &&
            _selected != null)
        ? _engine
            .legalSlidesFrom(_selected!.x, _selected!.y)
            .map((m) => math.Point<int>(m.toRow, m.toCol))
            .toSet()
        : const <math.Point<int>>{};

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = _engine.isPlacementPhase
          ? 'Bot (${_difficulty.label}) is placing (${_engine.placementsLeftThisTurn} left)...'
          : 'Bot (${_difficulty.label}) is sliding...';
    } else if (_engine.isPlacementPhase) {
      status =
          'Phase 1 · Place ${_engine.placementsLeftThisTurn} piece${_engine.placementsLeftThisTurn == 1 ? "" : "s"} (avoid center shield)';
    } else if (_engine.turnNotice != null) {
      status = _engine.turnNotice;
    } else {
      status = _selected == null
          ? 'Phase 2 · Tap a piece to slide & sandwich enemies'
          : 'Tap an adjacent empty square to slide';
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
      scores: List<int>.from(_engine.captured),
      vsBot: _engine.vsBot,
      scoreUnit: ' cap',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'The Seega duel ended in a tie!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} dominated Seega in ${_engine.moveCount} moves!',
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
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: ArcadeColors.bgBoard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: activeColor.withValues(alpha: 0.55),
              width: 2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: activeColor.withValues(alpha: 0.15),
                blurRadius: 24,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: List<Widget>.generate(SeegaEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(SeegaEngine.size, (c) {
                      final pt = math.Point<int>(r, c);
                      final owner = _engine.board[r][c];
                      final isCenter = SeegaEngine.isCenter(r, c);
                      final isSelected = _selected == pt;
                      final isTarget = targets.contains(pt);
                      final canPlaceHere = !isBotTurn &&
                          _engine.isPlacementPhase &&
                          !isCenter &&
                          owner == null;
                      final wasLast = _engine.lastTarget == pt;

                      Color bg = (r + c).isEven
                          ? const Color(0xFF131D32)
                          : const Color(0xFF0E1526);
                      if (isCenter) {
                        bg = ArcadeColors.amber.withValues(alpha: 0.16);
                      }
                      if (isTarget) {
                        bg = activeColor.withValues(alpha: 0.24);
                      } else if (wasLast) {
                        bg = Color.lerp(bg, Colors.white, 0.07)!;
                      }

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleTap(r, c),
                          child: Container(
                            margin: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? Colors.white
                                    : isTarget
                                        ? activeColor
                                        : isCenter
                                            ? ArcadeColors.amber.withValues(alpha: 0.55)
                                            : canPlaceHere
                                                ? activeColor.withValues(alpha: 0.25)
                                                : Colors.white.withValues(alpha: 0.08),
                                width: isSelected || isTarget ? 2 : 1,
                              ),
                            ),
                            child: Center(
                              child: owner != null
                                  ? _SeegaDisc(
                                      color: ArcadeColors.playerColor(owner),
                                      isSelected: isSelected,
                                      isShielded: isCenter,
                                    )
                                  : isTarget
                                      ? FractionallySizedBox(
                                          widthFactor: 0.34,
                                          heightFactor: 0.34,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: activeColor,
                                            ),
                                          ),
                                        )
                                      : isCenter
                                          ? Icon(
                                              Icons.shield_rounded,
                                              size: 20,
                                              color: ArcadeColors.amber.withValues(alpha: 0.65),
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

class _SeegaDisc extends StatelessWidget {
  const _SeegaDisc({
    required this.color,
    required this.isSelected,
    required this.isShielded,
  });

  final Color color;
  final bool isSelected;
  final bool isShielded;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: 0.72,
      heightFactor: 0.72,
      child: Container(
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
                : isShielded
                    ? ArcadeColors.amber
                    : Colors.black.withValues(alpha: 0.35),
            width: isSelected || isShielded ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? <BoxShadow>[
                  BoxShadow(color: color.withValues(alpha: 0.75), blurRadius: 10),
                ]
              : null,
        ),
        child: isShielded
            ? const Icon(Icons.shield_rounded, size: 15, color: ArcadeColors.bgDeep)
            : null,
      ),
    );
  }
}
