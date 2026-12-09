import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';

/// Tic-Tac-Toe engine supporting 3x3 (3-in-a-row) and 4x4 (4-in-a-row) with Minimax & Alpha-Beta AI.
class TicTacToeEngine {
  TicTacToeEngine({
    int gridSize = 3,
    this.vsBot = false,
  }) : gridSize = gridSize == 4 ? 4 : 3 {
    reset();
  }

  int gridSize; // 3 or 4
  bool vsBot;
  late List<int?> cells; // null, 0 (X), or 1 (O)
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex; // null on draw
  List<int> winningLine = const <int>[];

  final List<int> _moveHistory = <int>[];
  final math.Random _rng = math.Random();

  bool get canUndo => _moveHistory.isNotEmpty;

  late List<List<int>> _winLines;

  void reset({int? nextGridSize, bool? nextVsBot}) {
    if (nextGridSize != null) gridSize = nextGridSize == 4 ? 4 : 3;
    if (nextVsBot != null) vsBot = nextVsBot;

    cells = List<int?>.filled(gridSize * gridSize, null);
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    winningLine = const <int>[];
    _moveHistory.clear();
    _winLines = _buildWinLines(gridSize);
  }

  static List<List<int>> _buildWinLines(int n) {
    final lines = <List<int>>[];
    // Rows
    for (int r = 0; r < n; r++) {
      lines.add(List<int>.generate(n, (c) => r * n + c));
    }
    // Columns
    for (int c = 0; c < n; c++) {
      lines.add(List<int>.generate(n, (r) => r * n + c));
    }
    // Main diagonal
    lines.add(List<int>.generate(n, (i) => i * n + i));
    // Anti-diagonal
    lines.add(List<int>.generate(n, (i) => i * n + (n - 1 - i)));
    return lines;
  }

  bool applyMove(int index) {
    if (isFinished || index < 0 || index >= cells.length) return false;
    if (cells[index] != null) return false;

    cells[index] = currentPlayer;
    _moveHistory.add(index);
    moveCount++;

    _evaluateBoardState();
    if (!isFinished) {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  void _evaluateBoardState() {
    for (final line in _winLines) {
      final first = cells[line[0]];
      if (first == null) continue;
      bool allMatch = true;
      for (int i = 1; i < line.length; i++) {
        if (cells[line[i]] != first) {
          allMatch = false;
          break;
        }
      }
      if (allMatch) {
        isFinished = true;
        winnerIndex = first;
        winningLine = line;
        return;
      }
    }

    if (cells.every((c) => c != null)) {
      isFinished = true;
      winnerIndex = null;
      winningLine = const <int>[];
      return;
    }

    isFinished = false;
    winnerIndex = null;
    winningLine = const <int>[];
  }

  bool undo() {
    if (_moveHistory.isEmpty) return false;
    // In vsBot mode, undo back to the human's turn when possible
    if (vsBot && _moveHistory.length >= 2 && currentPlayer == 0 && !isFinished) {
      final botSq = _moveHistory.removeLast();
      cells[botSq] = null;
      moveCount--;
    }
    final lastSq = _moveHistory.removeLast();
    final owner = cells[lastSq];
    cells[lastSq] = null;
    moveCount--;
    if (owner != null) {
      currentPlayer = owner;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    _evaluateBoardState();
    return true;
  }

  // ==================== 3-TIER BOT AI ====================

  int? chooseBotMove({BotDifficulty difficulty = BotDifficulty.hard}) {
    final empty = <int>[];
    for (int i = 0; i < cells.length; i++) {
      if (cells[i] == null) empty.add(i);
    }
    if (empty.isEmpty) return null;

    final ai = currentPlayer;
    final opp = 1 - ai;

    if (difficulty == BotDifficulty.easy) {
      final winSq = _findImmediateWin(cells, ai);
      if (winSq != null && _rng.nextDouble() < 0.4) return winSq;
      return empty[_rng.nextInt(empty.length)];
    }

    if (difficulty == BotDifficulty.hard) {
      final winSq = _findImmediateWin(cells, ai);
      if (winSq != null) return winSq;
      final blockSq = _findImmediateWin(cells, opp);
      if (blockSq != null) return blockSq;

      // Strategic preference: center, then corners, then random
      final preferred = gridSize == 3
          ? const <int>[4, 0, 2, 6, 8, 1, 3, 5, 7]
          : const <int>[5, 6, 9, 10, 0, 3, 12, 15, 1, 2, 4, 7, 8, 11, 13, 14];
      final topChoices = preferred.where((sq) => cells[sq] == null).toList();
      if (topChoices.isNotEmpty) {
        return topChoices.first;
      }
      return empty[_rng.nextInt(empty.length)];
    }

    // Super Hard
    if (gridSize == 3) {
      return _bestMinimaxMove3x3(ai);
    } else {
      return _bestAlphaBeta4x4(ai);
    }
  }

  int? _findImmediateWin(List<int?> b, int player) {
    for (final line in _winLines) {
      int count = 0;
      int? emptySq;
      bool blocked = false;
      for (final sq in line) {
        if (b[sq] == player) {
          count++;
        } else if (b[sq] == null) {
          emptySq = sq;
        } else {
          blocked = true;
          break;
        }
      }
      if (!blocked && count == gridSize - 1 && emptySq != null) {
        return emptySq;
      }
    }
    return null;
  }

  int _bestMinimaxMove3x3(int ai) {
    final copy = List<int?>.from(cells);
    int bestScore = -99999;
    final bestMoves = <int>[];

    // Fast opening book on empty 3x3 board
    if (moveCount == 0) {
      const cornersAndCenter = <int>[4, 0, 2, 6, 8];
      return cornersAndCenter[_rng.nextInt(cornersAndCenter.length)];
    }

    for (int i = 0; i < 9; i++) {
      if (copy[i] != null) continue;
      copy[i] = ai;
      final score = _minimax3x3(copy, 1 - ai, ai, 0, -99999, 99999);
      copy[i] = null;
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(i);
      } else if (score == bestScore) {
        bestMoves.add(i);
      }
    }
    return bestMoves[_rng.nextInt(bestMoves.length)];
  }

  int _minimax3x3(
    List<int?> b,
    int turn,
    int ai,
    int depth,
    int alpha,
    int beta,
  ) {
    final winner = _checkWinner(b);
    if (winner == ai) return 100 - depth;
    if (winner == 1 - ai) return depth - 100;
    if (b.every((c) => c != null)) return 0;

    if (turn == ai) {
      int best = -99999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        b[i] = turn;
        final val = _minimax3x3(b, 1 - turn, ai, depth + 1, alpha, beta);
        b[i] = null;
        if (val > best) best = val;
        if (best > alpha) alpha = best;
        if (alpha >= beta) break;
      }
      return best;
    } else {
      int best = 99999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        b[i] = turn;
        final val = _minimax3x3(b, 1 - turn, ai, depth + 1, alpha, beta);
        b[i] = null;
        if (val < best) best = val;
        if (best < beta) beta = best;
        if (alpha >= beta) break;
      }
      return best;
    }
  }

  int _bestAlphaBeta4x4(int ai) {
    final winSq = _findImmediateWin(cells, ai);
    if (winSq != null) return winSq;
    final blockSq = _findImmediateWin(cells, 1 - ai);
    if (blockSq != null) return blockSq;

    final copy = List<int?>.from(cells);
    int bestScore = -999999;
    final bestMoves = <int>[];

    // Order moves center-first for better pruning
    const order = <int>[5, 6, 9, 10, 0, 3, 12, 15, 1, 2, 4, 7, 8, 11, 13, 14];

    for (final sq in order) {
      if (copy[sq] != null) continue;
      copy[sq] = ai;
      final score = -_alphaBeta4x4(copy, 1 - ai, 3, -999999, 999999, order);
      copy[sq] = null;
      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(sq);
      } else if (score == bestScore) {
        bestMoves.add(sq);
      }
    }
    return bestMoves[_rng.nextInt(bestMoves.length)];
  }

  int _alphaBeta4x4(
    List<int?> b,
    int turn,
    int depth,
    int alpha,
    int beta,
    List<int> order,
  ) {
    final winner = _checkWinner(b);
    if (winner == turn) return 10000 + depth * 50;
    if (winner == 1 - turn) return -10000 - depth * 50;
    if (b.every((c) => c != null)) return 0;
    if (depth <= 0) return _eval4x4(b, turn);

    int best = -999999;
    for (final sq in order) {
      if (b[sq] != null) continue;
      b[sq] = turn;
      final score = -_alphaBeta4x4(b, 1 - turn, depth - 1, -beta, -alpha, order);
      b[sq] = null;
      if (score > best) best = score;
      if (score > alpha) alpha = score;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _eval4x4(List<int?> b, int player) {
    int score = 0;
    final opp = 1 - player;
    for (final line in _winLines) {
      int pCount = 0;
      int oCount = 0;
      for (final sq in line) {
        if (b[sq] == player) pCount++;
        if (b[sq] == opp) oCount++;
      }
      if (pCount > 0 && oCount == 0) {
        score += pCount == 3 ? 120 : (pCount == 2 ? 25 : 4);
      } else if (oCount > 0 && pCount == 0) {
        score -= oCount == 3 ? 130 : (oCount == 2 ? 28 : 4);
      }
    }
    // Center control
    for (final c in const <int>[5, 6, 9, 10]) {
      if (b[c] == player) score += 8;
      if (b[c] == opp) score -= 8;
    }
    return score;
  }

  int? _checkWinner(List<int?> b) {
    for (final line in _winLines) {
      final first = b[line[0]];
      if (first == null) continue;
      bool match = true;
      for (int i = 1; i < line.length; i++) {
        if (b[line[i]] != first) {
          match = false;
          break;
        }
      }
      if (match) return first;
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'gridSize': gridSize,
        'vsBot': vsBot,
        'cells': cells,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'winningLine': winningLine,
        'history': _moveHistory,
      };

  static TicTacToeEngine fromJson(Map<String, dynamic> json) {
    final engine = TicTacToeEngine(
      gridSize: ((json['gridSize'] as num?) ?? 3).toInt(),
      vsBot: (json['vsBot'] as bool?) ?? false,
    );
    final rawCells = json['cells'] as List?;
    if (rawCells != null && rawCells.length == engine.cells.length) {
      for (int i = 0; i < rawCells.length; i++) {
        engine.cells[i] = (rawCells[i] as num?)?.toInt();
      }
    }
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    final rawWin = json['winningLine'] as List?;
    if (rawWin != null) {
      engine.winningLine = rawWin.map((e) => (e as num).toInt()).toList();
    }
    final rawHist = json['history'] as List?;
    if (rawHist != null) {
      engine._moveHistory
        ..clear()
        ..addAll(rawHist.map((e) => (e as num).toInt()));
    }
    engine._evaluateBoardState();
    return engine;
  }
}

/// Interactive Tic-Tac-Toe screen (3x3 & 4x4) wrapping [GameShell].
class TicTacToeScreen extends StatefulWidget {
  const TicTacToeScreen({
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
  State<TicTacToeScreen> createState() => _TicTacToeScreenState();
}

class _TicTacToeScreenState extends State<TicTacToeScreen>
    with SingleTickerProviderStateMixin {
  late TicTacToeEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  late AnimationController _winLaserCtrl;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  List<int> _roundWins = <int>[0, 0];
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _winLaserCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.ticTacToe);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = TicTacToeEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
      if (snap.scores.length == 2) {
        _roundWins = List<int>.from(snap.scores);
      }
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.ticTacToe);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = TicTacToeEngine(
        gridSize: 3,
        vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
      );
      _sessionId = 'ttt_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _roundWins = <int>[0, 0];
    }
    _showVictoryOverlay = _engine.isFinished;
    if (_engine.winningLine.isNotEmpty) {
      _winLaserCtrl.value = 1.0;
    }
    _isNewHighScore = false;
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _winLaserCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProgressOrResult() async {
    if (_engine.isFinished) {
      final isNew = await widget.cache.recordResult(
        gameId: GameId.ticTacToe,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_roundWins),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) {
        setState(() => _isNewHighScore = isNew);
      }
      return;
    }

    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.ticTacToe,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_roundWins),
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

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 340), () {
        if (!mounted || _engine.isFinished) return;
        final sq = _engine.chooseBotMove(difficulty: _difficulty);
        if (sq != null) {
          _executeMove(sq);
        }
      });
    }
  }

  void _handleCellTap(int sq) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;
    if (_engine.cells[sq] != null) return;
    _executeMove(sq);
  }

  Future<void> _executeMove(int sq) async {
    if (!_engine.applyMove(sq)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

    if (_engine.isFinished) {
      if (_engine.winnerIndex != null) {
        _roundWins[_engine.winnerIndex!]++;
        _winLaserCtrl.forward(from: 0);
      }
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.winnerIndex == null
            ? ArcadeSfx.tick
            : (_engine.vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win),
      );
      setState(() {
        _showVictoryOverlay = true;
      });
    } else {
      setState(() {});
    }

    await _saveProgressOrResult();
    _maybeTriggerBot();
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo()) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      _winLaserCtrl.reset();
      setState(() {
        _showVictoryOverlay = false;
      });
      _saveProgressOrResult();
    }
  }

  void _handleRestart({bool? nextVsBot, int? nextGridSize, bool resetWins = false}) {
    _botTimer?.cancel();
    _winLaserCtrl.reset();
    setState(() {
      _difficulty = _nextDifficulty;
      if (resetWins) _roundWins = <int>[0, 0];
      _engine.reset(
        nextGridSize: nextGridSize,
        nextVsBot: nextVsBot,
      );
      _sessionId = 'ttt_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveProgressOrResult();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.ticTacToe);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final n = _engine.gridSize;

    final gridToggle = Container(
      decoration: BoxDecoration(
        color: ArcadeColors.bgElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <int>[3, 4].map((size) {
          final selected = n == size;
          return GestureDetector(
            onTap: () {
              if (!selected) {
                ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                _handleRestart(nextGridSize: size, resetWins: true);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? meta.accentColor.withValues(alpha: 0.24)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${size}×$size',
                style: TextStyle(
                  color: selected
                      ? meta.accentColor
                      : ArcadeColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    final winnerName = _engine.winnerIndex == null
        ? 'Draw'
        : (_engine.winnerIndex == 0
            ? (_playerNames.isNotEmpty ? _playerNames[0] : 'Player 1 (X)')
            : (_engine.vsBot
                ? 'Bot (${_difficulty.label})'
                : (_playerNames.length > 1 ? _playerNames[1] : 'Player 2 (O)')));

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _roundWins,
      vsBot: _engine.vsBot,
      extraControl: gridToggle,
      scoreUnit: ' wins',
      statusBanner: _engine.isFinished
          ? null
          : (isBotThinking
              ? 'Bot (${_difficulty.label}) is thinking...'
              : 'Place ${_engine.currentPlayer == 0 ? "X" : "O"} · Align $n in a row to win'),
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Grid locked in a tactical draw!'
          : '$winnerName aligned $n in a row in ${_engine.moveCount} moves!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo ? _handleUndo : null,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot, resetWins: true),
      board: AspectRatio(
        aspectRatio: 1,
        child: Container(
          padding: const EdgeInsets.all(12),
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
            builder: (context, constraints) {
              final boardSize = constraints.biggest.shortestSide;
              final winSet = _engine.winningLine.toSet();

              return Stack(
                children: <Widget>[
                  Column(
                    children: List<Widget>.generate(n, (r) {
                      return Expanded(
                        child: Row(
                          children: List<Widget>.generate(n, (c) {
                            final sq = r * n + c;
                            final owner = _engine.cells[sq];
                            final isWinCell = winSet.contains(sq);
                            final cellColor = owner != null
                                ? ArcadeColors.playerColor(owner)
                                : ArcadeColors.borderSubtle;

                            return Expanded(
                              child: Padding(
                                padding: EdgeInsets.all(n == 3 ? 6 : 4),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _handleCellTap(sq),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    decoration: BoxDecoration(
                                      color: isWinCell
                                          ? cellColor.withValues(alpha: 0.24)
                                          : ArcadeColors.bgSurface,
                                      borderRadius: BorderRadius.circular(
                                        n == 3 ? 18 : 13,
                                      ),
                                      border: Border.all(
                                        color: isWinCell
                                            ? cellColor
                                            : (owner != null
                                                ? cellColor.withValues(
                                                    alpha: 0.45)
                                                : ArcadeColors.borderSubtle),
                                        width: isWinCell ? 2.2 : 1.2,
                                      ),
                                      boxShadow: isWinCell
                                          ? <BoxShadow>[
                                              BoxShadow(
                                                color: cellColor.withValues(
                                                    alpha: 0.35),
                                                blurRadius: 14,
                                              ),
                                            ]
                                          : const <BoxShadow>[],
                                    ),
                                    child: Center(
                                      child: owner == null
                                          ? const SizedBox.shrink()
                                          : FractionallySizedBox(
                                              widthFactor: 0.58,
                                              heightFactor: 0.58,
                                              child: _VectorMark(
                                                isX: owner == 0,
                                                color: ArcadeColors.playerColor(
                                                    owner),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      );
                    }),
                  ),
                  if (_engine.winningLine.isNotEmpty)
                    IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _winLaserCtrl,
                        builder: (context, _) {
                          return CustomPaint(
                            size: Size(boardSize, boardSize),
                            painter: _WinLaserPainter(
                              gridSize: n,
                              winningLine: _engine.winningLine,
                              progress: Curves.easeOutCubic
                                  .transform(_winLaserCtrl.value),
                              color: ArcadeColors.playerColor(
                                _engine.winnerIndex ?? 0,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VectorMark extends StatelessWidget {
  const _VectorMark({required this.isX, required this.color});

  final bool isX;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        return CustomPaint(
          painter: _VectorMarkPainter(isX: isX, color: color, progress: t),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _VectorMarkPainter extends CustomPainter {
  _VectorMarkPainter({
    required this.isX,
    required this.color,
    required this.progress,
  });

  final bool isX;
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeW = (size.width * 0.16).clamp(4.0, 10.0);
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW * 1.9
      ..strokeCap = StrokeCap.round;

    final mainPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;

    if (isX) {
      final p1 = Offset(0, 0);
      final p2 = Offset(size.width, size.height);
      final p3 = Offset(size.width, 0);
      final p4 = Offset(0, size.height);

      final t1 = (progress * 2).clamp(0.0, 1.0);
      final t2 = ((progress - 0.5) * 2).clamp(0.0, 1.0);

      final end1 = Offset.lerp(p1, p2, t1)!;
      canvas.drawLine(p1, end1, glowPaint);
      canvas.drawLine(p1, end1, mainPaint);

      if (t2 > 0) {
        final end2 = Offset.lerp(p3, p4, t2)!;
        canvas.drawLine(p3, end2, glowPaint);
        canvas.drawLine(p3, end2, mainPaint);
      }
    } else {
      final rect = Offset.zero & size;
      final sweep = math.pi * 2 * progress;
      canvas.drawArc(rect, -math.pi / 2, sweep, false, glowPaint);
      canvas.drawArc(rect, -math.pi / 2, sweep, false, mainPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _VectorMarkPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isX != isX ||
      oldDelegate.color != color;
}

class _WinLaserPainter extends CustomPainter {
  _WinLaserPainter({
    required this.gridSize,
    required this.winningLine,
    required this.progress,
    required this.color,
  });

  final int gridSize;
  final List<int> winningLine;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (winningLine.length < 2 || progress <= 0) return;
    final cell = size.width / gridSize;

    Offset centerFor(int sq) {
      final r = sq ~/ gridSize;
      final c = sq % gridSize;
      return Offset((c + 0.5) * cell, (r + 0.5) * cell);
    }

    final start = centerFor(winningLine.first);
    final end = centerFor(winningLine.last);
    final currentEnd = Offset.lerp(start, end, progress)!;

    canvas.drawLine(
      start,
      currentEnd,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      start,
      currentEnd,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _WinLaserPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.winningLine != winningLine ||
      oldDelegate.gridSize != gridSize;
}
