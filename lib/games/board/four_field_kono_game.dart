import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

class KonoMove {
  const KonoMove({
    required this.fromRow,
    required this.fromCol,
    required this.toRow,
    required this.toCol,
    required this.isCapture,
  });

  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  final bool isCapture;
}

/// Pure Dart engine & Alpha-Beta AI for Korean Four-Field Kono (4×4).
class FourFieldKonoEngine {
  FourFieldKonoEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 4;

  bool vsBot;
  late List<List<int?>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  int quietMoves = 0;
  bool isFinished = false;
  int? winnerIndex;
  math.Point<int>? lastTarget;
  final List<Map<String, dynamic>> _undoStack = <Map<String, dynamic>>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int?>>.generate(
      size,
      (r) => List<int?>.filled(size, r < 2 ? 1 : 0),
    );
    currentPlayer = 0;
    moveCount = 0;
    quietMoves = 0;
    isFinished = false;
    winnerIndex = null;
    lastTarget = null;
    _undoStack.clear();
  }

  List<int> captureScores() {
    int p0 = 0;
    int p1 = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == 0) p0++;
        if (board[r][c] == 1) p1++;
      }
    }
    return <int>[8 - p1, 8 - p0];
  }

  int _pieceCount(int player, List<List<int?>> b) {
    int n = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] == player) n++;
      }
    }
    return n;
  }

  List<KonoMove> legalMovesFor(int player, [List<List<int?>>? customBoard]) {
    final b = customBoard ?? board;
    final enemy = 1 - player;
    final captures = <KonoMove>[];
    final slides = <KonoMove>[];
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
          final mr = r + d[0];
          final mc = c + d[1];
          if (mr < 0 || mr >= size || mc < 0 || mc >= size) continue;

          if (b[mr][mc] == null) {
            slides.add(
              KonoMove(
                fromRow: r,
                fromCol: c,
                toRow: mr,
                toCol: mc,
                isCapture: false,
              ),
            );
          } else if (b[mr][mc] == player) {
            final jr = r + d[0] * 2;
            final jc = c + d[1] * 2;
            if (jr >= 0 &&
                jr < size &&
                jc >= 0 &&
                jc < size &&
                b[jr][jc] == enemy) {
              captures.add(
                KonoMove(
                  fromRow: r,
                  fromCol: c,
                  toRow: jr,
                  toCol: jc,
                  isCapture: true,
                ),
              );
            }
          }
        }
      }
    }
    return captures.isNotEmpty ? captures : slides;
  }

  List<KonoMove> legalMovesFrom(int r, int c) {
    if (isFinished) return const <KonoMove>[];
    return legalMovesFor(currentPlayer)
        .where((m) => m.fromRow == r && m.fromCol == c)
        .toList();
  }

  void _pushUndo() {
    _undoStack.add(toJson());
    if (_undoStack.length > 60) _undoStack.removeAt(0);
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

  bool applyMove(KonoMove move) {
    if (isFinished) return false;
    final legal = legalMovesFor(currentPlayer);
    final ok = legal.any(
      (m) =>
          m.fromRow == move.fromRow &&
          m.fromCol == move.fromCol &&
          m.toRow == move.toRow &&
          m.toCol == move.toCol,
    );
    if (!ok) return false;

    _pushUndo();
    board[move.fromRow][move.fromCol] = null;
    board[move.toRow][move.toCol] = currentPlayer;
    lastTarget = math.Point<int>(move.toRow, move.toCol);
    moveCount++;

    if (move.isCapture) {
      quietMoves = 0;
    } else {
      quietMoves++;
    }

    final next = 1 - currentPlayer;
    if (_pieceCount(next, board) <= 1) {
      isFinished = true;
      winnerIndex = currentPlayer;
      return true;
    }

    currentPlayer = next;
    if (legalMovesFor(next).isEmpty) {
      isFinished = true;
      winnerIndex = 1 - next;
      return true;
    }

    if (quietMoves >= 60) {
      isFinished = true;
      final p0 = _pieceCount(0, board);
      final p1 = _pieceCount(1, board);
      winnerIndex = p0 == p1 ? null : (p0 > p1 ? 0 : 1);
    }
    return true;
  }

  KonoMove? chooseBotMove(BotDifficulty difficulty) {
    final moves = legalMovesFor(currentPlayer);
    if (moves.isEmpty) return null;
    final rng = math.Random();

    if (difficulty == BotDifficulty.easy) {
      return moves[rng.nextInt(moves.length)];
    }

    final int depth = difficulty == BotDifficulty.hard ? 2 : 5;
    int bestScore = -999999;
    final bestMoves = <KonoMove>[];
    int alpha = -999999;
    const int beta = 999999;

    for (final m in moves) {
      final prevDest = board[m.toRow][m.toCol];
      board[m.fromRow][m.fromCol] = null;
      board[m.toRow][m.toCol] = currentPlayer;

      final score = -_alphaBeta(1 - currentPlayer, depth - 1, -beta, -alpha);

      board[m.fromRow][m.fromCol] = currentPlayer;
      board[m.toRow][m.toCol] = prevDest;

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

  int _alphaBeta(int player, int depth, int alpha, int beta) {
    final myCount = _pieceCount(player, board);
    final enemy = 1 - player;
    final enemyCount = _pieceCount(enemy, board);
    if (myCount <= 1) return -40000 - depth * 50;
    if (enemyCount <= 1) return 40000 + depth * 50;

    final moves = legalMovesFor(player);
    if (moves.isEmpty) return -40000 - depth * 50;
    if (depth <= 0) return _evaluate(player, myCount, enemyCount, moves);

    int best = -999999;
    for (final m in moves) {
      final prevDest = board[m.toRow][m.toCol];
      board[m.fromRow][m.fromCol] = null;
      board[m.toRow][m.toCol] = player;

      final val = -_alphaBeta(enemy, depth - 1, -beta, -alpha);

      board[m.fromRow][m.fromCol] = player;
      board[m.toRow][m.toCol] = prevDest;

      if (val > best) best = val;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _evaluate(int player, int myCount, int enemyCount, List<KonoMove> myMoves) {
    final enemy = 1 - player;
    final enemyMoves = legalMovesFor(enemy);
    final myCaptures = myMoves.where((m) => m.isCapture).length;
    final enemyCaptures = enemyMoves.where((m) => m.isCapture).length;

    int centerControl = 0;
    for (int r = 1; r <= 2; r++) {
      for (int c = 1; c <= 2; c++) {
        if (board[r][c] == player) centerControl++;
        if (board[r][c] == enemy) centerControl--;
      }
    }

    return (myCount - enemyCount) * 120 +
        (myCaptures - enemyCaptures) * 34 +
        (myMoves.length - enemyMoves.length) * 9 +
        centerControl * 8;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'board': board,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'quietMoves': quietMoves,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'lastTarget':
            lastTarget == null ? null : <int>[lastTarget!.x, lastTarget!.y],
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
    currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    quietMoves = ((json['quietMoves'] as num?) ?? 0).toInt();
    isFinished = (json['isFinished'] as bool?) ?? false;
    winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawLt = json['lastTarget'];
    lastTarget = (rawLt is List && rawLt.length == 2)
        ? math.Point<int>((rawLt[0] as num).toInt(), (rawLt[1] as num).toInt())
        : null;
  }

  static FourFieldKonoEngine fromJson(Map<String, dynamic> json) {
    final engine = FourFieldKonoEngine();
    engine._applySnapshot(json);
    return engine;
  }
}

/// Interactive Four-Field Kono (4×4 Korean capture) game screen.
class FourFieldKonoScreen extends StatefulWidget {
  const FourFieldKonoScreen({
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
  State<FourFieldKonoScreen> createState() => _FourFieldKonoScreenState();
}

class _FourFieldKonoScreenState extends State<FourFieldKonoScreen> {
  late FourFieldKonoEngine _engine;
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
    widget.cache.markGameOpened(GameId.fourFieldKono);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = FourFieldKonoEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.fourFieldKono);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = FourFieldKonoEngine(
        vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      );
      _sessionId = 'ffk_${DateTime.now().millisecondsSinceEpoch}';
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
    final scores = _engine.captureScores();
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.fourFieldKono,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: scores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.fourFieldKono,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: scores,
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
      _botTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) _executeMove(move);
      });
    }
  }

  Future<void> _executeMove(KonoMove move) async {
    if (!_engine.applyMove(move)) return;
    if (move.isCapture) {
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
      _selected = null;
      if (_engine.isFinished) _showVictoryOverlay = true;
    });
    await _persistState();
    _maybeTriggerBot();
  }

  void _handleTap(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_selected != null) {
      final moves = _engine.legalMovesFrom(_selected!.x, _selected!.y);
      final match = moves.where((m) => m.toRow == r && m.toCol == c);
      if (match.isNotEmpty) {
        _executeMove(match.first);
        return;
      }
      if (_selected!.x == r && _selected!.y == c) {
        setState(() => _selected = null);
        return;
      }
    }

    if (_engine.legalMovesFrom(r, c).isNotEmpty) {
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
      _sessionId = 'ffk_${DateTime.now().millisecondsSinceEpoch}';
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
    final meta = GameCatalog.byId(GameId.fourFieldKono);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final allLegal = isBotTurn
        ? const <KonoMove>[]
        : _engine.legalMovesFor(_engine.currentPlayer);
    final movableOrigins = allLegal
        .map((m) => math.Point<int>(m.fromRow, m.fromCol))
        .toSet();
    final hasCapture = allLegal.any((m) => m.isCapture);

    final selectedMoves = (!isBotTurn && _selected != null)
        ? _engine.legalMovesFrom(_selected!.x, _selected!.y)
        : const <KonoMove>[];
    final targetSquares = selectedMoves
        .map((m) => math.Point<int>(m.toRow, m.toCol))
        .toSet();

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotTurn) {
      status = 'Bot (${_difficulty.label}) is planning a leap...';
    } else if (_selected != null) {
      status = hasCapture
          ? 'Tap a glowing enemy square to leap & capture!'
          : 'Tap a glowing empty square to slide';
    } else if (hasCapture) {
      status = 'CAPTURE AVAILABLE! Leap over an ally onto an enemy';
    } else {
      status = 'Tap a highlighted piece to slide 1 step';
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
      scores: _engine.captureScores(),
      vsBot: _engine.vsBot,
      scoreUnit: ' cap',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Four-Field Kono ended in a draw!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} conquered the 4×4 grid in ${_engine.moveCount} moves!',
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
          padding: const EdgeInsets.all(14),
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
          child: CustomPaint(
            painter: _KonoGridPainter(),
            child: Column(
              children: List<Widget>.generate(FourFieldKonoEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(FourFieldKonoEngine.size, (c) {
                      final pt = math.Point<int>(r, c);
                      final owner = _engine.board[r][c];
                      final isSelected = _selected == pt;
                      final canSelect = movableOrigins.contains(pt);
                      final isTarget = targetSquares.contains(pt);
                      final isCaptureTarget = isTarget && owner != null;
                      final wasLast = _engine.lastTarget == pt;

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleTap(r, c),
                          child: Container(
                            margin: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isTarget
                                  ? activeColor.withValues(alpha: 0.2)
                                  : wasLast
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : const Color(0xFF10182C),
                              border: Border.all(
                                color: isSelected
                                    ? Colors.white
                                    : isCaptureTarget
                                        ? ArcadeColors.amber
                                        : isTarget
                                            ? activeColor
                                            : canSelect
                                                ? activeColor.withValues(alpha: 0.5)
                                                : Colors.white.withValues(alpha: 0.14),
                                width: isSelected || isCaptureTarget
                                    ? 2.6
                                    : isTarget
                                        ? 2
                                        : 1.2,
                              ),
                            ),
                            child: Center(
                              child: owner != null
                                  ? _KonoPiece(
                                      color: ArcadeColors.playerColor(owner),
                                      isSelected: isSelected,
                                      isTarget: isCaptureTarget,
                                      canSelect: canSelect,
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

class _KonoGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 2.4;

    final stepX = size.width / 4;
    final stepY = size.height / 4;
    for (int i = 0; i < 4; i++) {
      final cx = stepX * (i + 0.5);
      final cy = stepY * (i + 0.5);
      canvas.drawLine(
        Offset(stepX * 0.5, cy),
        Offset(size.width - stepX * 0.5, cy),
        paint,
      );
      canvas.drawLine(
        Offset(cx, stepY * 0.5),
        Offset(cx, size.height - stepY * 0.5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _KonoPiece extends StatelessWidget {
  const _KonoPiece({
    required this.color,
    required this.isSelected,
    required this.isTarget,
    required this.canSelect,
  });

  final Color color;
  final bool isSelected;
  final bool isTarget;
  final bool canSelect;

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
              Colors.white.withValues(alpha: 0.75),
              color,
              Color.lerp(color, Colors.black, 0.38)!,
            ],
            stops: const <double>[0.0, 0.44, 1.0],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: (isTarget ? ArcadeColors.amber : color)
                  .withValues(alpha: isSelected || isTarget ? 0.85 : 0.45),
              blurRadius: isSelected || isTarget ? 12 : 6,
            ),
          ],
        ),
        child: isTarget
            ? const Icon(Icons.bolt_rounded, color: Colors.white, size: 18)
            : canSelect && !isSelected
                ? Center(
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                  )
                : null,
      ),
    );
  }
}
