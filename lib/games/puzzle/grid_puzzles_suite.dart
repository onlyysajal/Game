import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import '../../core/widgets/privacy_curtain.dart';

String _puzzlePlayerName(
  int index,
  bool vsBot,
  BotDifficulty difficulty,
  List<String> names,
) {
  if (vsBot && index == 1) {
    return 'Bot (${difficulty.label})';
  }
  if (index >= 0 && index < names.length && names[index].trim().isNotEmpty) {
    return names[index].trim();
  }
  return 'Player ${index + 1}';
}

String _makeSessionId(String prefix) =>
    '${prefix}_${DateTime.now().millisecondsSinceEpoch}';

// =============================================================================
// 1. SUDOKU (9x9 Procedural Generator + Notes + Accuracy Duel + 3-Tier Bot)
// =============================================================================

class _SudokuMove {
  const _SudokuMove(this.row, this.col, this.digit);
  final int row;
  final int col;
  final int digit;
}

class _SudokuEngine {
  _SudokuEngine({BotDifficulty presetDifficulty = BotDifficulty.hard}) {
    reset(presetDifficulty: presetDifficulty);
  }

  final math.Random _rng = math.Random();
  late List<int> solution; // 81 ints (1..9)
  late List<int> board; // 81 ints (0 = empty, 1..9 = filled)
  late List<bool> fixed; // 81 bools (true = given clue)
  late List<int?> owners; // 81 ints (null = clue/empty, 0/1 = player)
  late List<Set<int>> notes; // 81 sets of pencil digits
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset({BotDifficulty presetDifficulty = BotDifficulty.hard}) {
    solution = _generateSolvedBoard();
    final targetClues = switch (presetDifficulty) {
      BotDifficulty.easy => 42,
      BotDifficulty.hard => 34,
      BotDifficulty.superHard => 27,
    };
    board = List<int>.from(solution);
    final order = List<int>.generate(81, (i) => i)..shuffle(_rng);
    int remaining = 81;
    for (final idx in order) {
      if (remaining <= targetClues) break;
      final backup = board[idx];
      board[idx] = 0;
      if (_hasUniqueSolution(board)) {
        remaining--;
      } else {
        board[idx] = backup;
      }
    }
    fixed = List<bool>.generate(81, (i) => board[i] != 0);
    owners = List<int?>.filled(81, null);
    notes = List<Set<int>>.generate(81, (_) => <int>{});
    scores = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  List<int> _generateSolvedBoard() {
    final g = List<List<int>>.generate(
      9,
      (r) => List<int>.generate(
        9,
        (c) => (r * 3 + r ~/ 3 + c) % 9 + 1,
      ),
    );
    final digits = List<int>.generate(9, (i) => i + 1)..shuffle(_rng);
    for (int r = 0; r < 9; r++) {
      for (int c = 0; c < 9; c++) {
        g[r][c] = digits[g[r][c] - 1];
      }
    }
    // Permute rows within bands.
    for (int b = 0; b < 3; b++) {
      final rows = <int>[b * 3, b * 3 + 1, b * 3 + 2]..shuffle(_rng);
      final copy = <List<int>>[
        List<int>.from(g[rows[0]]),
        List<int>.from(g[rows[1]]),
        List<int>.from(g[rows[2]]),
      ];
      for (int i = 0; i < 3; i++) {
        g[b * 3 + i] = copy[i];
      }
    }
    // Permute cols within stacks.
    for (int s = 0; s < 3; s++) {
      final cols = <int>[s * 3, s * 3 + 1, s * 3 + 2]..shuffle(_rng);
      for (int r = 0; r < 9; r++) {
        final c0 = g[r][cols[0]];
        final c1 = g[r][cols[1]];
        final c2 = g[r][cols[2]];
        g[r][s * 3] = c0;
        g[r][s * 3 + 1] = c1;
        g[r][s * 3 + 2] = c2;
      }
    }
    // Permute bands.
    final bands = <int>[0, 1, 2]..shuffle(_rng);
    final bandCopy = List<List<int>>.generate(
      9,
      (i) => List<int>.from(g[bands[i ~/ 3] * 3 + (i % 3)]),
    );
    // Permute stacks.
    final stacks = <int>[0, 1, 2]..shuffle(_rng);
    final flat = List<int>.filled(81, 0);
    final transpose = _rng.nextBool();
    for (int r = 0; r < 9; r++) {
      for (int c = 0; c < 9; c++) {
        final sc = stacks[c ~/ 3] * 3 + (c % 3);
        final val = bandCopy[r][sc];
        if (transpose) {
          flat[c * 9 + r] = val;
        } else {
          flat[r * 9 + c] = val;
        }
      }
    }
    return flat;
  }

  bool _hasUniqueSolution(List<int> grid) {
    final rowMask = List<int>.filled(9, 0);
    final colMask = List<int>.filled(9, 0);
    final boxMask = List<int>.filled(9, 0);
    for (int i = 0; i < 81; i++) {
      final v = grid[i];
      if (v != 0) {
        final r = i ~/ 9;
        final c = i % 9;
        final b = (r ~/ 3) * 3 + (c ~/ 3);
        final bit = 1 << v;
        if ((rowMask[r] & bit) != 0 ||
            (colMask[c] & bit) != 0 ||
            (boxMask[b] & bit) != 0) {
          return false;
        }
        rowMask[r] |= bit;
        colMask[c] |= bit;
        boxMask[b] |= bit;
      }
    }

    int count = 0;
    void dfs() {
      if (count >= 2) return;
      int bestIdx = -1;
      int bestMask = 0;
      int bestPop = 10;
      for (int i = 0; i < 81; i++) {
        if (grid[i] != 0) continue;
        final r = i ~/ 9;
        final c = i % 9;
        final b = (r ~/ 3) * 3 + (c ~/ 3);
        final used = rowMask[r] | colMask[c] | boxMask[b];
        final avail = (~used) & 0x3FE; // bits 1..9
        if (avail == 0) return;
        final pop = _bitCount(avail);
        if (pop < bestPop) {
          bestPop = pop;
          bestIdx = i;
          bestMask = avail;
          if (pop == 1) break;
        }
      }
      if (bestIdx == -1) {
        count++;
        return;
      }
      final r = bestIdx ~/ 9;
      final c = bestIdx % 9;
      final b = (r ~/ 3) * 3 + (c ~/ 3);
      for (int d = 1; d <= 9; d++) {
        final bit = 1 << d;
        if ((bestMask & bit) == 0) continue;
        grid[bestIdx] = d;
        rowMask[r] |= bit;
        colMask[c] |= bit;
        boxMask[b] |= bit;
        dfs();
        grid[bestIdx] = 0;
        rowMask[r] &= ~bit;
        colMask[c] &= ~bit;
        boxMask[b] &= ~bit;
        if (count >= 2) return;
      }
    }

    dfs();
    return count == 1;
  }

  static int _bitCount(int x) {
    int c = 0;
    int v = x;
    while (v != 0) {
      v &= v - 1;
      c++;
    }
    return c;
  }

  List<int> candidatesAt(int r, int c) {
    if (board[r * 9 + c] != 0) return const <int>[];
    final usedArr = List<bool>.filled(10, false);
    for (int i = 0; i < 9; i++) {
      usedArr[board[r * 9 + i]] = true;
      usedArr[board[i * 9 + c]] = true;
    }
    final br = (r ~/ 3) * 3;
    final bc = (c ~/ 3) * 3;
    for (int dr = 0; dr < 3; dr++) {
      for (int dc = 0; dc < 3; dc++) {
        usedArr[board[(br + dr) * 9 + (bc + dc)]] = true;
      }
    }
    final res = <int>[];
    for (int d = 1; d <= 9; d++) {
      if (!usedArr[d]) res.add(d);
    }
    return res;
  }

  void toggleNote(int r, int c, int digit) {
    final idx = r * 9 + c;
    if (isFinished || board[idx] != 0) return;
    if (!notes[idx].remove(digit)) {
      notes[idx].add(digit);
    }
  }

  void clearNotes(int r, int c) {
    final idx = r * 9 + c;
    if (board[idx] == 0) {
      notes[idx].clear();
    }
  }

  /// Returns true if valid entry, false if mistake, null if ignored.
  bool? placeDigit(int r, int c, int digit) {
    final idx = r * 9 + c;
    if (isFinished || board[idx] != 0) return null;
    moveCount++;
    if (solution[idx] == digit) {
      board[idx] = digit;
      owners[idx] = currentPlayer;
      notes[idx].clear();
      _clearPeerNotes(r, c, digit);
      scores[currentPlayer] += 10;
      final completed = !board.contains(0);
      if (completed) {
        isFinished = true;
        winnerIndex = scores[0] == scores[1]
            ? null
            : (scores[0] > scores[1] ? 0 : 1);
      } else {
        currentPlayer = 1 - currentPlayer;
      }
      return true;
    } else {
      scores[currentPlayer] -= 5;
      currentPlayer = 1 - currentPlayer;
      return false;
    }
  }

  void _clearPeerNotes(int r, int c, int digit) {
    for (int i = 0; i < 9; i++) {
      notes[r * 9 + i].remove(digit);
      notes[i * 9 + c].remove(digit);
    }
    final br = (r ~/ 3) * 3;
    final bc = (c ~/ 3) * 3;
    for (int dr = 0; dr < 3; dr++) {
      for (int dc = 0; dc < 3; dc++) {
        notes[(br + dr) * 9 + (bc + dc)].remove(digit);
      }
    }
  }

  _SudokuMove? chooseBotMove(BotDifficulty difficulty) {
    final empties = <int>[];
    for (int i = 0; i < 81; i++) {
      if (board[i] == 0) empties.add(i);
    }
    if (empties.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final idx = empties[_rng.nextInt(empties.length)];
      final r = idx ~/ 9;
      final c = idx % 9;
      final correct = solution[idx];
      if (_rng.nextDouble() < 0.58) {
        return _SudokuMove(r, c, correct);
      }
      final wrong = List<int>.generate(9, (i) => i + 1)
        ..remove(correct);
      return _SudokuMove(r, c, wrong[_rng.nextInt(wrong.length)]);
    }

    // Gather candidate lists for all empty cells.
    final candMap = <int, List<int>>{};
    final nakedSingles = <int>[];
    for (final idx in empties) {
      final cands = candidatesAt(idx ~/ 9, idx % 9);
      candMap[idx] = cands;
      if (cands.length == 1) nakedSingles.add(idx);
    }

    if (difficulty == BotDifficulty.hard) {
      if (nakedSingles.isNotEmpty) {
        final idx = nakedSingles[_rng.nextInt(nakedSingles.length)];
        return _SudokuMove(idx ~/ 9, idx % 9, candMap[idx]!.first);
      }
      empties.sort((a, b) => candMap[a]!.length.compareTo(candMap[b]!.length));
      final idx = empties.first;
      final cands = candMap[idx]!;
      final correct = solution[idx];
      if (_rng.nextDouble() < 0.85 || cands.length <= 1) {
        return _SudokuMove(idx ~/ 9, idx % 9, correct);
      }
      final alt = cands.where((d) => d != correct).toList();
      final digit = alt.isNotEmpty ? alt[_rng.nextInt(alt.length)] : correct;
      return _SudokuMove(idx ~/ 9, idx % 9, digit);
    }

    // Super Hard: naked singles, then hidden singles in rows/cols/boxes, else MRV exact.
    if (nakedSingles.isNotEmpty) {
      final idx = nakedSingles.first;
      return _SudokuMove(idx ~/ 9, idx % 9, solution[idx]);
    }
    // Check hidden singles in units.
    for (int u = 0; u < 9; u++) {
      final rowCells = List<int>.generate(9, (c) => u * 9 + c);
      final colCells = List<int>.generate(9, (r) => r * 9 + u);
      final br = (u ~/ 3) * 3;
      final bc = (u % 3) * 3;
      final boxCells = <int>[
        for (int dr = 0; dr < 3; dr++)
          for (int dc = 0; dc < 3; dc++) (br + dr) * 9 + (bc + dc),
      ];
      for (final unit in <List<int>>[rowCells, colCells, boxCells]) {
        for (int d = 1; d <= 9; d++) {
          final spots = <int>[];
          for (final idx in unit) {
            if (board[idx] == 0 && (candMap[idx]?.contains(d) ?? false)) {
              spots.add(idx);
            }
          }
          if (spots.length == 1) {
            final idx = spots.first;
            return _SudokuMove(idx ~/ 9, idx % 9, d);
          }
        }
      }
    }
    empties.sort((a, b) => candMap[a]!.length.compareTo(candMap[b]!.length));
    final idx = empties.first;
    return _SudokuMove(idx ~/ 9, idx % 9, solution[idx]);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'solution': solution,
        'board': board,
        'fixed': fixed,
        'owners': owners,
        'notes': notes.map((s) => s.toList()).toList(),
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static _SudokuEngine fromJson(Map<String, dynamic> json) {
    final e = _SudokuEngine();
    e.solution = (json['solution'] as List).map((x) => (x as num).toInt()).toList();
    e.board = (json['board'] as List).map((x) => (x as num).toInt()).toList();
    e.fixed = (json['fixed'] as List).map((x) => x as bool).toList();
    e.owners = (json['owners'] as List)
        .map((x) => x == null ? null : (x as num).toInt())
        .toList();
    e.notes = (json['notes'] as List)
        .map((l) => (l as List).map((x) => (x as num).toInt()).toSet())
        .toList();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return e;
  }
}

class SudokuScreen extends StatefulWidget {
  const SudokuScreen({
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
  State<SudokuScreen> createState() => _SudokuScreenState();
}

class _SudokuScreenState extends State<SudokuScreen> {
  late _SudokuEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _errorTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _notesMode = false;
  int? _selectedIdx;
  int? _errorIdx;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String? _feedbackBanner;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.sudoku);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _SudokuEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.sudoku);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _SudokuEngine(presetDifficulty: _difficulty);
      _sessionId = _makeSessionId('sudoku');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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
    _errorTimer?.cancel();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _applyDigit(move.row, move.col, move.digit, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.sudoku,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.sudoku,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _applyDigit(int r, int c, int digit, {bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    final idx = r * 9 + c;

    if (!fromBot && _notesMode) {
      if (_engine.board[idx] != 0) return;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _engine.toggleNote(r, c, digit);
      });
      _saveMidGame();
      return;
    }

    final actor = _engine.currentPlayer;
    final result = _engine.placeDigit(r, c, digit);
    if (result == null) return;

    if (result) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
      setState(() {
        _selectedIdx = idx;
        _errorIdx = null;
        _feedbackBanner =
            '${_puzzlePlayerName(actor, _vsBot, _difficulty, _playerNames)} +10 pts!';
      });
      if (_engine.isFinished) {
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        _finishGame();
      } else {
        _saveMidGame();
        _maybeTriggerBotTurn();
      }
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      _errorTimer?.cancel();
      setState(() {
        _selectedIdx = idx;
        _errorIdx = idx;
        _feedbackBanner =
            '${_puzzlePlayerName(actor, _vsBot, _difficulty, _playerNames)} missed (-5 pts)';
      });
      _errorTimer = Timer(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        setState(() => _errorIdx = null);
      });
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    _errorTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(presetDifficulty: _difficulty);
      _sessionId = _makeSessionId('sudoku');
      _elapsedSeconds = 0;
      _selectedIdx = null;
      _errorIdx = null;
      _feedbackBanner = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.sudoku);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final selectedVal =
        _selectedIdx != null ? _engine.board[_selectedIdx!] : 0;
    final selectedR = _selectedIdx != null ? _selectedIdx! ~/ 9 : -1;
    final selectedC = _selectedIdx != null ? _selectedIdx! % 9 : -1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is solving...'
            : (_feedbackBanner ??
                (_notesMode
                    ? 'Pencil Mode: toggle candidate notes'
                    : 'Tap an empty cell & enter 1–9 (+10 / -5)'));

    final remainingCount = List<int>.filled(10, 9);
    for (final v in _engine.board) {
      if (v >= 1 && v <= 9) remainingCount[v]--;
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Deadlock tie at ${_engine.scores[0]} pts!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} wins the 9×9 logic duel!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const padAreaH = 98.0;
          final gridSide = math
              .min(constraints.maxWidth, constraints.maxHeight - padAreaH)
              .clamp(200.0, 460.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: gridSide,
                height: gridSide,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.55),
                      width: 2,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.14),
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: Column(
                    children: List<Widget>.generate(9, (r) {
                      return Expanded(
                        child: Row(
                          children: List<Widget>.generate(9, (c) {
                            final idx = r * 9 + c;
                            final val = _engine.board[idx];
                            final isFixed = _engine.fixed[idx];
                            final owner = _engine.owners[idx];
                            final isSelected = _selectedIdx == idx;
                            final isError = _errorIdx == idx;
                            final isSameUnit = _selectedIdx != null &&
                                (r == selectedR ||
                                    c == selectedC ||
                                    (r ~/ 3 == selectedR ~/ 3 &&
                                        c ~/ 3 == selectedC ~/ 3));
                            final isMatchingDigit =
                                selectedVal != 0 && val == selectedVal;

                            Color bg = ArcadeColors.bgElevated.withValues(alpha: 0.55);
                            if (isSameUnit) {
                              bg = ArcadeColors.bgElevated.withValues(alpha: 0.95);
                            }
                            if (isMatchingDigit) {
                              bg = activeColor.withValues(alpha: 0.22);
                            }
                            if (isSelected) {
                              bg = activeColor.withValues(alpha: 0.3);
                            }
                            if (isError) {
                              bg = ArcadeColors.coral.withValues(alpha: 0.42);
                            }

                            final rightThick = (c == 2 || c == 5);
                            final bottomThick = (r == 2 || r == 5);

                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (_engine.isFinished) return;
                                  ArcadeHaptics.tap(
                                      enabled: widget.cache.hapticsEnabled);
                                  setState(() => _selectedIdx = idx);
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: bg,
                                    border: Border(
                                      top: BorderSide(
                                        color: ArcadeColors.borderSubtle,
                                        width: r == 0 ? 0.8 : 0.4,
                                      ),
                                      left: BorderSide(
                                        color: ArcadeColors.borderSubtle,
                                        width: c == 0 ? 0.8 : 0.4,
                                      ),
                                      right: BorderSide(
                                        color: rightThick
                                            ? ArcadeColors.cyan
                                                .withValues(alpha: 0.55)
                                            : ArcadeColors.borderSubtle,
                                        width: rightThick ? 2.0 : 0.4,
                                      ),
                                      bottom: BorderSide(
                                        color: bottomThick
                                            ? ArcadeColors.cyan
                                                .withValues(alpha: 0.55)
                                            : ArcadeColors.borderSubtle,
                                        width: bottomThick ? 2.0 : 0.4,
                                      ),
                                    ),
                                  ),
                                  child: isSelected
                                      ? Container(
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: activeColor,
                                              width: 1.6,
                                            ),
                                          ),
                                          child: _buildCellContent(
                                            val: val,
                                            isFixed: isFixed,
                                            owner: owner,
                                            notes: _engine.notes[idx],
                                            cellSize: gridSide / 9,
                                          ),
                                        )
                                      : _buildCellContent(
                                          val: val,
                                          isFixed: isFixed,
                                          owner: owner,
                                          notes: _engine.notes[idx],
                                          cellSize: gridSide / 9,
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
              const SizedBox(height: 8),
              SizedBox(
                width: math.max(gridSide, math.min(constraints.maxWidth, 420.0)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        _CompactToolButton(
                          icon: _notesMode
                              ? Icons.edit_rounded
                              : Icons.edit_outlined,
                          label: _notesMode ? 'Pencil: ON' : 'Pencil: OFF',
                          color: _notesMode
                              ? ArcadeColors.amber
                              : ArcadeColors.textSecondary,
                          active: _notesMode,
                          onTap: () {
                            ArcadeHaptics.tap(
                                enabled: widget.cache.hapticsEnabled);
                            setState(() => _notesMode = !_notesMode);
                          },
                        ),
                        _CompactToolButton(
                          icon: Icons.backspace_outlined,
                          label: 'Clear Notes',
                          color: ArcadeColors.textSecondary,
                          active: false,
                          onTap: () {
                            if (_selectedIdx == null) return;
                            ArcadeHaptics.tap(
                                enabled: widget.cache.hapticsEnabled);
                            setState(() {
                              _engine.clearNotes(
                                  _selectedIdx! ~/ 9, _selectedIdx! % 9);
                            });
                            _saveMidGame();
                          },
                        ),
                        if (_selectedIdx != null &&
                            _engine.board[_selectedIdx!] == 0 &&
                            !isBotTurn)
                          Text(
                            'Cell (${selectedR + 1},${selectedC + 1})',
                            style: TextStyle(
                              color: activeColor,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: List<Widget>.generate(9, (i) {
                        final d = i + 1;
                        final done = remainingCount[d] <= 0;
                        final canTap = !isBotTurn &&
                            !_engine.isFinished &&
                            _selectedIdx != null &&
                            _engine.board[_selectedIdx!] == 0 &&
                            (!done || _notesMode);
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: i < 8 ? 4 : 0),
                            child: GestureDetector(
                              onTap: canTap
                                  ? () => _applyDigit(
                                      _selectedIdx! ~/ 9, _selectedIdx! % 9, d)
                                  : null,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: done
                                      ? ArcadeColors.bgSurface
                                      : (_notesMode
                                          ? ArcadeColors.amber
                                              .withValues(alpha: 0.16)
                                          : ArcadeColors.bgElevated),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: canTap
                                        ? (_notesMode
                                            ? ArcadeColors.amber
                                                .withValues(alpha: 0.7)
                                            : activeColor.withValues(alpha: 0.6))
                                        : ArcadeColors.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  '$d',
                                  style: TextStyle(
                                    color: done
                                        ? ArcadeColors.textMuted
                                            .withValues(alpha: 0.45)
                                        : (_notesMode
                                            ? ArcadeColors.amber
                                            : ArcadeColors.textPrimary),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCellContent({
    required int val,
    required bool isFixed,
    required int? owner,
    required Set<int> notes,
    required double cellSize,
  }) {
    if (val != 0) {
      final color = isFixed
          ? ArcadeColors.textPrimary
          : ArcadeColors.playerColor(owner ?? 0);
      return Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$val',
            style: TextStyle(
              color: color,
              fontSize: (cellSize * 0.55).clamp(12.0, 24.0),
              fontWeight: isFixed ? FontWeight.w800 : FontWeight.w900,
            ),
          ),
        ),
      );
    }
    if (notes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: Column(
        children: List<Widget>.generate(3, (nr) {
          return Expanded(
            child: Row(
              children: List<Widget>.generate(3, (nc) {
                final d = nr * 3 + nc + 1;
                final present = notes.contains(d);
                return Expanded(
                  child: Center(
                    child: present
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$d',
                              style: const TextStyle(
                                color: ArcadeColors.amber,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                height: 1.0,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }
}

// =============================================================================
// 2. 2048 NEON (4x4 Swipe + Arrow Controls + 2-Ply Expectimax Bot)
// =============================================================================

enum _Dir2048 { up, down, left, right }

class _SlideResult2048 {
  const _SlideResult2048(this.grid, this.points, this.moved);
  final List<int> grid;
  final int points;
  final bool moved;
}

class _Game2048Engine {
  _Game2048Engine() {
    reset();
  }

  final math.Random _rng = math.Random();
  late List<int> grid;
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  bool reached2048 = false;
  int highestTile = 2;

  void reset() {
    grid = List<int>.filled(16, 0);
    scores = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    reached2048 = false;
    _spawnTile(grid);
    _spawnTile(grid);
    highestTile = grid.reduce(math.max);
  }

  void _spawnTile(List<int> g) {
    final empties = <int>[];
    for (int i = 0; i < 16; i++) {
      if (g[i] == 0) empties.add(i);
    }
    if (empties.isEmpty) return;
    final idx = empties[_rng.nextInt(empties.length)];
    g[idx] = _rng.nextDouble() < 0.9 ? 2 : 4;
  }

  static _SlideResult2048 simulateSlide(List<int> src, _Dir2048 dir) {
    final out = List<int>.filled(16, 0);
    int totalPts = 0;
    bool moved = false;

    for (int i = 0; i < 4; i++) {
      final line = <int>[];
      for (int j = 0; j < 4; j++) {
        final idx = switch (dir) {
          _Dir2048.left => i * 4 + j,
          _Dir2048.right => i * 4 + (3 - j),
          _Dir2048.up => j * 4 + i,
          _Dir2048.down => (3 - j) * 4 + i,
        };
        line.add(src[idx]);
      }

      final compact = line.where((v) => v != 0).toList();
      final merged = <int>[];
      int k = 0;
      while (k < compact.length) {
        if (k + 1 < compact.length && compact[k] == compact[k + 1]) {
          final val = compact[k] * 2;
          merged.add(val);
          totalPts += val;
          k += 2;
        } else {
          merged.add(compact[k]);
          k++;
        }
      }
      while (merged.length < 4) {
        merged.add(0);
      }

      for (int j = 0; j < 4; j++) {
        final idx = switch (dir) {
          _Dir2048.left => i * 4 + j,
          _Dir2048.right => i * 4 + (3 - j),
          _Dir2048.up => j * 4 + i,
          _Dir2048.down => (3 - j) * 4 + i,
        };
        out[idx] = merged[j];
        if (out[idx] != src[idx]) moved = true;
      }
    }
    return _SlideResult2048(out, totalPts, moved);
  }

  static bool hasAnyMove(List<int> g) {
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        final v = g[r * 4 + c];
        if (v == 0) return true;
        if (c < 3 && g[r * 4 + c + 1] == v) return true;
        if (r < 3 && g[(r + 1) * 4 + c] == v) return true;
      }
    }
    return false;
  }

  /// Returns merge points if moved, or null if invalid move.
  int? slide(_Dir2048 dir) {
    if (isFinished) return null;
    final res = simulateSlide(grid, dir);
    if (!res.moved) return null;

    grid = res.grid;
    _spawnTile(grid);
    moveCount++;
    scores[currentPlayer] += res.points;
    highestTile = grid.reduce(math.max);

    if (highestTile >= 2048 && !reached2048) {
      reached2048 = true;
      scores[currentPlayer] += 250;
      isFinished = true;
      winnerIndex = scores[0] == scores[1]
          ? null
          : (scores[0] > scores[1] ? 0 : 1);
      return res.points + 250;
    }

    if (!hasAnyMove(grid)) {
      isFinished = true;
      winnerIndex = scores[0] == scores[1]
          ? null
          : (scores[0] > scores[1] ? 0 : 1);
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return res.points;
  }

  _Dir2048? chooseBotMove(BotDifficulty difficulty) {
    final valid = <_Dir2048>[];
    for (final dir in _Dir2048.values) {
      if (simulateSlide(grid, dir).moved) valid.add(dir);
    }
    if (valid.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      return valid[_rng.nextInt(valid.length)];
    }

    if (difficulty == BotDifficulty.hard) {
      _Dir2048 bestDir = valid.first;
      double bestScore = -1e18;
      for (final dir in valid) {
        final res = simulateSlide(grid, dir);
        final score = res.points * 2.2 + _evaluateBoard(res.grid);
        if (score > bestScore) {
          bestScore = score;
          bestDir = dir;
        }
      }
      return bestDir;
    }

    // Super Hard: 2-ply Expectimax (Player -> Chance Spawn -> Player).
    _Dir2048 bestDir = valid.first;
    double bestVal = -1e18;
    for (final dir in valid) {
      final res = simulateSlide(grid, dir);
      final expected = _expectiChance(res.grid, depth: 1) + res.points * 1.4;
      if (expected > bestVal) {
        bestVal = expected;
        bestDir = dir;
      }
    }
    return bestDir;
  }

  double _expectiChance(List<int> g, {required int depth}) {
    final empties = <int>[];
    for (int i = 0; i < 16; i++) {
      if (g[i] == 0) empties.add(i);
    }
    if (empties.isEmpty) return _evaluateBoard(g);

    // Cap sampled spawn positions to keep Expectimax instantaneous.
    final sampled = empties.length <= 6
        ? empties
        : empties.sublist(0, 6);

    double total = 0;
    for (final idx in sampled) {
      g[idx] = 2;
      final v2 = depth > 0 ? _expectiMax(g) : _evaluateBoard(g);
      g[idx] = 4;
      final v4 = depth > 0 ? _expectiMax(g) : _evaluateBoard(g);
      g[idx] = 0;
      total += 0.9 * v2 + 0.1 * v4;
    }
    return total / sampled.length;
  }

  double _expectiMax(List<int> g) {
    double best = -1e18;
    bool any = false;
    for (final dir in _Dir2048.values) {
      final res = simulateSlide(g, dir);
      if (!res.moved) continue;
      any = true;
      final v = res.points * 1.2 + _evaluateBoard(res.grid);
      if (v > best) best = v;
    }
    return any ? best : _evaluateBoard(g) - 500;
  }

  static double _evaluateBoard(List<int> g) {
    const snakeWeights = <int>[
      15, 14, 13, 12,
      8, 9, 10, 11,
      7, 6, 5, 4,
      0, 1, 2, 3,
    ];
    int empties = 0;
    double snake = 0;
    double smoothness = 0;
    int maxVal = 0;
    int maxIdx = 0;

    final logs = List<double>.filled(16, 0);
    for (int i = 0; i < 16; i++) {
      final v = g[i];
      if (v == 0) {
        empties++;
      } else {
        final lv = math.log(v) / math.ln2;
        logs[i] = lv;
        snake += lv * snakeWeights[i];
        if (v > maxVal) {
          maxVal = v;
          maxIdx = i;
        }
      }
    }

    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        final idx = r * 4 + c;
        if (logs[idx] == 0) continue;
        if (c + 1 < 4 && logs[idx + 1] != 0) {
          smoothness -= (logs[idx] - logs[idx + 1]).abs();
        }
        if (r + 1 < 4 && logs[idx + 4] != 0) {
          smoothness -= (logs[idx] - logs[idx + 4]).abs();
        }
      }
    }

    // Monotonicity across rows and columns.
    double mono = 0;
    for (int r = 0; r < 4; r++) {
      double inc = 0;
      double dec = 0;
      for (int c = 0; c < 3; c++) {
        final a = logs[r * 4 + c];
        final b = logs[r * 4 + c + 1];
        if (a > b) {
          dec += b - a;
        } else {
          inc += a - b;
        }
      }
      mono += math.max(inc, dec);
    }
    for (int c = 0; c < 4; c++) {
      double inc = 0;
      double dec = 0;
      for (int r = 0; r < 3; r++) {
        final a = logs[r * 4 + c];
        final b = logs[(r + 1) * 4 + c];
        if (a > b) {
          dec += b - a;
        } else {
          inc += a - b;
        }
      }
      mono += math.max(inc, dec);
    }

    final cornerBonus = maxIdx == 0 ? 18.0 : 0.0;
    return empties * 12.0 + snake * 1.4 + smoothness * 2.4 + mono * 3.0 + cornerBonus;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'grid': grid,
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'reached2048': reached2048,
      };

  static _Game2048Engine fromJson(Map<String, dynamic> json) {
    final e = _Game2048Engine();
    e.grid = (json['grid'] as List).map((x) => (x as num).toInt()).toList();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    e.reached2048 = (json['reached2048'] as bool?) ?? false;
    e.highestTile = e.grid.reduce(math.max);
    return e;
  }
}

class Game2048Screen extends StatefulWidget {
  const Game2048Screen({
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
  State<Game2048Screen> createState() => _Game2048ScreenState();
}

class _Game2048ScreenState extends State<Game2048Screen> {
  late _Game2048Engine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  Offset _dragDelta = Offset.zero;
  int _lastMergeGain = 0;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.game2048);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _Game2048Engine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.game2048);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _Game2048Engine();
      _sessionId = _makeSessionId('2048');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final dir = _engine.chooseBotMove(_difficulty);
        if (dir != null) {
          _performSlide(dir, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.game2048,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.game2048,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _performSlide(_Dir2048 dir, {bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final pts = _engine.slide(dir);
    if (pts == null) {
      if (!fromBot) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      return;
    }

    if (pts > 0) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.move,
      );
    }

    setState(() {
      _lastMergeGain = pts;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      _finishGame();
    } else {
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = _makeSessionId('2048');
      _elapsedSeconds = 0;
      _lastMergeGain = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  Color _tileColor(int val) {
    return switch (val) {
      2 => const Color(0xFF1E2942),
      4 => const Color(0xFF233554),
      8 => ArcadeColors.cyan.withValues(alpha: 0.25),
      16 => ArcadeColors.cyan.withValues(alpha: 0.42),
      32 => ArcadeColors.emerald.withValues(alpha: 0.34),
      64 => ArcadeColors.emerald.withValues(alpha: 0.52),
      128 => ArcadeColors.amber.withValues(alpha: 0.38),
      256 => ArcadeColors.amber.withValues(alpha: 0.56),
      512 => ArcadeColors.coral.withValues(alpha: 0.45),
      1024 => ArcadeColors.violet.withValues(alpha: 0.55),
      >= 2048 => ArcadeColors.amber,
      _ => ArcadeColors.bgElevated,
    };
  }

  Color _tileBorder(int val) {
    return switch (val) {
      2 => ArcadeColors.borderSubtle,
      4 => ArcadeColors.borderBright,
      8 || 16 => ArcadeColors.cyan,
      32 || 64 => ArcadeColors.emerald,
      128 || 256 => ArcadeColors.amber,
      512 => ArcadeColors.coral,
      1024 => ArcadeColors.violet,
      >= 2048 => Colors.white,
      _ => ArcadeColors.borderSubtle,
    };
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.game2048);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Expectimax Bot (${_difficulty.label}) thinking...'
            : _lastMergeGain > 0
                ? 'Merged +$_lastMergeGain pts · Top tile: ${_engine.highestTile}'
                : 'Swipe board or tap arrows · Top tile: ${_engine.highestTile}';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Even tie at ${_engine.scores[0]} pts!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} wins (top tile ${_engine.highestTile})!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const arrowBarH = 60.0;
          final gridSide = math
              .min(constraints.maxWidth, constraints.maxHeight - arrowBarH)
              .clamp(190.0, 420.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GestureDetector(
                onPanStart: (_) => _dragDelta = Offset.zero,
                onPanUpdate: (details) => _dragDelta += details.delta,
                onPanEnd: (_) {
                  if (_dragDelta.distance < 18) return;
                  if (_dragDelta.dx.abs() > _dragDelta.dy.abs()) {
                    _performSlide(
                        _dragDelta.dx > 0 ? _Dir2048.right : _Dir2048.left);
                  } else {
                    _performSlide(
                        _dragDelta.dy > 0 ? _Dir2048.down : _Dir2048.up);
                  }
                },
                child: SizedBox(
                  width: gridSide,
                  height: gridSide,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.55),
                        width: 2,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.16),
                          blurRadius: 22,
                        ),
                      ],
                    ),
                    child: Column(
                      children: List<Widget>.generate(4, (r) {
                        return Expanded(
                          child: Row(
                            children: List<Widget>.generate(4, (c) {
                              final val = _engine.grid[r * 4 + c];
                              final borderCol = _tileBorder(val);
                              return Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(4.5),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    curve: Curves.easeOut,
                                    decoration: BoxDecoration(
                                      color: val == 0
                                          ? ArcadeColors.bgElevated
                                              .withValues(alpha: 0.45)
                                          : _tileColor(val),
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: val == 0
                                            ? ArcadeColors.borderSubtle
                                            : borderCol.withValues(alpha: 0.85),
                                        width: val >= 64 ? 1.8 : 1.1,
                                      ),
                                      boxShadow: val >= 8
                                          ? <BoxShadow>[
                                              BoxShadow(
                                                color: borderCol
                                                    .withValues(alpha: 0.25),
                                                blurRadius: val >= 512 ? 14 : 8,
                                              ),
                                            ]
                                          : const <BoxShadow>[],
                                    ),
                                    child: val == 0
                                        ? const SizedBox.shrink()
                                        : Center(
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  '$val',
                                                  style: TextStyle(
                                                    color: val >= 2048
                                                        ? ArcadeColors.bgDeep
                                                        : ArcadeColors
                                                            .textPrimary,
                                                    fontSize: val >= 1000
                                                        ? 22
                                                        : val >= 100
                                                            ? 26
                                                            : 30,
                                                    fontWeight: FontWeight.w900,
                                                  ),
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
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _ArrowButton2048(
                    icon: Icons.keyboard_arrow_left_rounded,
                    enabled: !isBotTurn && !_engine.isFinished,
                    color: activeColor,
                    onTap: () => _performSlide(_Dir2048.left),
                  ),
                  const SizedBox(width: 8),
                  _ArrowButton2048(
                    icon: Icons.keyboard_arrow_up_rounded,
                    enabled: !isBotTurn && !_engine.isFinished,
                    color: activeColor,
                    onTap: () => _performSlide(_Dir2048.up),
                  ),
                  const SizedBox(width: 8),
                  _ArrowButton2048(
                    icon: Icons.keyboard_arrow_down_rounded,
                    enabled: !isBotTurn && !_engine.isFinished,
                    color: activeColor,
                    onTap: () => _performSlide(_Dir2048.down),
                  ),
                  const SizedBox(width: 8),
                  _ArrowButton2048(
                    icon: Icons.keyboard_arrow_right_rounded,
                    enabled: !isBotTurn && !_engine.isFinished,
                    color: activeColor,
                    onTap: () => _performSlide(_Dir2048.right),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ArrowButton2048 extends StatelessWidget {
  const _ArrowButton2048({
    required this.icon,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 52,
        height: 44,
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: enabled
                ? color.withValues(alpha: 0.65)
                : ArcadeColors.borderSubtle,
          ),
        ),
        child: Icon(
          icon,
          size: 28,
          color: enabled ? color : ArcadeColors.textMuted,
        ),
      ),
    );
  }
}

// =============================================================================
// 3. MINESWEEPER (8x8, 10 Mines, Safe First Tap, Flood Fill, Constraint AI)
// =============================================================================

enum _MineOutcome { ignored, safe, hitMine }

class _MinesweeperEngine {
  _MinesweeperEngine() {
    reset();
  }

  static const int size = 8;
  static const int totalCells = 64;
  static const int mineCount = 10;

  final math.Random _rng = math.Random();
  late List<bool> mines;
  late List<int> adjacent;
  late List<bool> revealed;
  late List<bool> flagged;
  late List<int?> revealedBy;
  late List<int> scores;
  bool minesGenerated = false;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  int? explodedIdx;

  void reset() {
    mines = List<bool>.filled(totalCells, false);
    adjacent = List<int>.filled(totalCells, 0);
    revealed = List<bool>.filled(totalCells, false);
    flagged = List<bool>.filled(totalCells, false);
    revealedBy = List<int?>.filled(totalCells, null);
    scores = <int>[0, 0];
    minesGenerated = false;
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    explodedIdx = null;
  }

  int get flagsPlaced => flagged.where((f) => f).length;
  int get safeRemaining {
    int rev = 0;
    for (int i = 0; i < totalCells; i++) {
      if (revealed[i] && !mines[i]) rev++;
    }
    return (totalCells - mineCount) - rev;
  }

  List<int> _neighbors(int idx) {
    final r = idx ~/ size;
    final c = idx % size;
    final res = <int>[];
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        if (dr == 0 && dc == 0) continue;
        final nr = r + dr;
        final nc = c + dc;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          res.add(nr * size + nc);
        }
      }
    }
    return res;
  }

  void _generateMinesSafe(int safeIdx) {
    final excluded = <int>{safeIdx, ..._neighbors(safeIdx)};
    final pool = <int>[
      for (int i = 0; i < totalCells; i++)
        if (!excluded.contains(i)) i,
    ]..shuffle(_rng);
    for (int i = 0; i < mineCount; i++) {
      mines[pool[i]] = true;
    }
    for (int i = 0; i < totalCells; i++) {
      if (mines[i]) continue;
      int cnt = 0;
      for (final n in _neighbors(i)) {
        if (mines[n]) cnt++;
      }
      adjacent[i] = cnt;
    }
    minesGenerated = true;
  }

  void toggleFlag(int r, int c) {
    final idx = r * size + c;
    if (isFinished || revealed[idx]) return;
    flagged[idx] = !flagged[idx];
  }

  _MineOutcome reveal(int r, int c) {
    final idx = r * size + c;
    if (isFinished || revealed[idx] || flagged[idx]) {
      return _MineOutcome.ignored;
    }
    if (!minesGenerated) {
      _generateMinesSafe(idx);
    }
    moveCount++;

    if (mines[idx]) {
      explodedIdx = idx;
      for (int i = 0; i < totalCells; i++) {
        if (mines[i]) revealed[i] = true;
      }
      isFinished = true;
      winnerIndex = 1 - currentPlayer;
      return _MineOutcome.hitMine;
    }

    // BFS flood-fill zero reveal.
    final queue = Queue<int>()..add(idx);
    revealed[idx] = true;
    revealedBy[idx] = currentPlayer;
    int gained = 1;

    while (queue.isNotEmpty) {
      final curr = queue.removeFirst();
      if (adjacent[curr] != 0) continue;
      for (final n in _neighbors(curr)) {
        if (!revealed[n] && !mines[n]) {
          revealed[n] = true;
          flagged[n] = false;
          revealedBy[n] = currentPlayer;
          gained++;
          if (adjacent[n] == 0) {
            queue.add(n);
          }
        }
      }
    }

    scores[currentPlayer] += gained;
    if (safeRemaining == 0) {
      isFinished = true;
      winnerIndex = scores[0] == scores[1]
          ? null
          : (scores[0] > scores[1] ? 0 : 1);
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return _MineOutcome.safe;
  }

  int? chooseBotCell(BotDifficulty difficulty) {
    final unrevealed = <int>[];
    for (int i = 0; i < totalCells; i++) {
      if (!revealed[i] && !flagged[i]) unrevealed.add(i);
    }
    if (unrevealed.isEmpty) {
      for (int i = 0; i < totalCells; i++) {
        if (!revealed[i]) {
          flagged[i] = false;
          unrevealed.add(i);
        }
      }
    }
    if (unrevealed.isEmpty) return null;

    if (!minesGenerated || difficulty == BotDifficulty.easy) {
      return unrevealed[_rng.nextInt(unrevealed.length)];
    }

    // Deductive fixpoint: pure single-cell logic (ignores possibly-erroneous user flags).
    final knownSafe = <int>{};
    final knownMines = <int>{};
    bool progress = true;
    while (progress) {
      progress = false;
      for (int i = 0; i < totalCells; i++) {
        if (!revealed[i] || mines[i]) continue;
        final adj = adjacent[i];
        final nbrs = _neighbors(i);
        int deducedMineCnt = 0;
        final unknownNbrs = <int>[];
        for (final n in nbrs) {
          if (knownMines.contains(n)) {
            deducedMineCnt++;
          } else if (!revealed[n] && !knownSafe.contains(n)) {
            unknownNbrs.add(n);
          }
        }
        if (unknownNbrs.isEmpty) continue;
        if (adj == deducedMineCnt) {
          knownSafe.addAll(unknownNbrs);
          progress = true;
        } else if (adj - deducedMineCnt == unknownNbrs.length) {
          knownMines.addAll(unknownNbrs);
          progress = true;
        }
      }
    }

    final safeChoices = knownSafe.where((i) => !revealed[i]).toList();
    if (safeChoices.isNotEmpty) {
      final unflaggedSafe = safeChoices.where((i) => !flagged[i]).toList();
      final pool = unflaggedSafe.isNotEmpty ? unflaggedSafe : safeChoices;
      final choice = pool[_rng.nextInt(pool.length)];
      flagged[choice] = false;
      return choice;
    }

    final nonMinePool =
        unrevealed.where((i) => !knownMines.contains(i)).toList();
    if (difficulty == BotDifficulty.hard) {
      final pool = nonMinePool.isNotEmpty ? nonMinePool : unrevealed;
      return pool[_rng.nextInt(pool.length)];
    }

    // Super Hard: Frontier constraint probability AI.
    final candidates = nonMinePool.isNotEmpty ? nonMinePool : unrevealed;
    final frontierSet = <int>{};
    final numberConstraints = <int, ({int needed, List<int> vars})>{};

    for (int i = 0; i < totalCells; i++) {
      if (!revealed[i] || mines[i] || adjacent[i] == 0) continue;
      final nbrs = _neighbors(i);
      int minesFound = 0;
      final vars = <int>[];
      for (final n in nbrs) {
        if (knownMines.contains(n)) {
          minesFound++;
        } else if (!revealed[n] && !knownSafe.contains(n)) {
          vars.add(n);
        }
      }
      if (vars.isNotEmpty) {
        numberConstraints[i] = (needed: adjacent[i] - minesFound, vars: vars);
        frontierSet.addAll(vars);
      }
    }

    final probMap = <int, double>{};
    // Group frontier cells into connected constraint components.
    final visited = <int>{};
    for (final start in frontierSet) {
      if (visited.contains(start)) continue;
      final compVars = <int>[];
      final compCons = <int>{};
      final q = Queue<int>()..add(start);
      visited.add(start);
      while (q.isNotEmpty) {
        final v = q.removeFirst();
        compVars.add(v);
        for (final entry in numberConstraints.entries) {
          if (entry.value.vars.contains(v)) {
            compCons.add(entry.key);
            for (final other in entry.value.vars) {
              if (!visited.contains(other)) {
                visited.add(other);
                q.add(other);
              }
            }
          }
        }
      }

      if (compVars.length <= 16) {
        final mineHits = List<int>.filled(compVars.length, 0);
        int totalSolutions = 0;
        final assign = List<int>.filled(compVars.length, 0);
        final varIdx = <int, int>{
          for (int i = 0; i < compVars.length; i++) compVars[i]: i,
        };
        final consList = compCons.map((k) => numberConstraints[k]!).toList();

        void solve(int pos) {
          // Prune violated or impossible constraints.
          for (final con in consList) {
            int placed = 0;
            int unassigned = 0;
            for (final v in con.vars) {
              final vi = varIdx[v]!;
              if (vi < pos) {
                placed += assign[vi];
              } else {
                unassigned++;
              }
            }
            if (placed > con.needed || placed + unassigned < con.needed) return;
          }
          if (pos == compVars.length) {
            totalSolutions++;
            for (int i = 0; i < compVars.length; i++) {
              mineHits[i] += assign[i];
            }
            return;
          }
          assign[pos] = 0;
          solve(pos + 1);
          assign[pos] = 1;
          solve(pos + 1);
        }

        solve(0);
        if (totalSolutions > 0) {
          for (int i = 0; i < compVars.length; i++) {
            probMap[compVars[i]] = mineHits[i] / totalSolutions;
          }
          continue;
        }
      }

      // Fallback local density for large components.
      for (final v in compVars) {
        double maxP = 0.0;
        for (final ck in compCons) {
          final con = numberConstraints[ck]!;
          if (con.vars.contains(v)) {
            maxP = math.max(maxP, con.needed / con.vars.length);
          }
        }
        probMap[v] = maxP;
      }
    }

    // Background probability for non-frontier cells.
    final remMines = math.max(0, mineCount - knownMines.length);
    final bgDenom = math.max(1, candidates.length);
    final bgProb = (remMines / bgDenom).clamp(0.0, 1.0);

    int bestCell = candidates.first;
    double bestProb = 2.0;
    for (final c in candidates) {
      final p = probMap[c] ?? bgProb;
      if (p < bestProb) {
        bestProb = p;
        bestCell = c;
      }
    }
    return bestCell;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mines': mines,
        'adjacent': adjacent,
        'revealed': revealed,
        'flagged': flagged,
        'revealedBy': revealedBy,
        'scores': scores,
        'minesGenerated': minesGenerated,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'explodedIdx': explodedIdx,
      };

  static _MinesweeperEngine fromJson(Map<String, dynamic> json) {
    final e = _MinesweeperEngine();
    e.mines = (json['mines'] as List).map((x) => x as bool).toList();
    e.adjacent = (json['adjacent'] as List).map((x) => (x as num).toInt()).toList();
    e.revealed = (json['revealed'] as List).map((x) => x as bool).toList();
    e.flagged = (json['flagged'] as List).map((x) => x as bool).toList();
    e.revealedBy = (json['revealedBy'] as List)
        .map((x) => x == null ? null : (x as num).toInt())
        .toList();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.minesGenerated = json['minesGenerated'] as bool;
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    e.explodedIdx = (json['explodedIdx'] as num?)?.toInt();
    return e;
  }
}

class MinesweeperScreen extends StatefulWidget {
  const MinesweeperScreen({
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
  State<MinesweeperScreen> createState() => _MinesweeperScreenState();
}

class _MinesweeperScreenState extends State<MinesweeperScreen> {
  late _MinesweeperEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _flagMode = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  static const List<Color> _numColors = <Color>[
    Colors.transparent,
    ArcadeColors.cyan,
    ArcadeColors.emerald,
    ArcadeColors.coral,
    ArcadeColors.violet,
    ArcadeColors.amber,
    Color(0xFF4CC9F0),
    Colors.white,
    ArcadeColors.textSecondary,
  ];

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.minesweeper);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _MinesweeperEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.minesweeper);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _MinesweeperEngine();
      _sessionId = _makeSessionId('mines');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final idx = _engine.chooseBotCell(_difficulty);
        if (idx != null) {
          _handleReveal(idx ~/ _MinesweeperEngine.size,
              idx % _MinesweeperEngine.size,
              fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.minesweeper,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.minesweeper,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _handleReveal(int r, int c, {bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    if (!fromBot && _flagMode) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
      setState(() => _engine.toggleFlag(r, c));
      _saveMidGame();
      return;
    }

    final outcome = _engine.reveal(r, c);
    if (outcome == _MineOutcome.ignored) return;

    if (outcome == _MineOutcome.hitMine) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      setState(() {});
      _finishGame();
    } else {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
      setState(() {});
      if (_engine.isFinished) {
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        _finishGame();
      } else {
        _saveMidGame();
        _maybeTriggerBotTurn();
      }
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = _makeSessionId('mines');
      _elapsedSeconds = 0;
      _flagMode = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.minesweeper);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) scanning frontier...'
            : '${_engine.safeRemaining} safe cells left · ${_MinesweeperEngine.mineCount - _engine.flagsPlaced} mines unmarked';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' tiles',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.explodedIdx != null
          ? 'Mine detonated! ${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} wins by survival!'
          : (_engine.winnerIndex == null
              ? 'All 54 safe tiles cleared in a tie!'
              : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} swept the most safe tiles!'),
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const barH = 54.0;
          final gridSide = math
              .min(constraints.maxWidth, constraints.maxHeight - barH)
              .clamp(200.0, 440.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: gridSide,
                height: gridSide,
                child: Container(
                  padding: const EdgeInsets.all(7),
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
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: Column(
                    children: List<Widget>.generate(_MinesweeperEngine.size, (r) {
                      return Expanded(
                        child: Row(
                          children:
                              List<Widget>.generate(_MinesweeperEngine.size, (c) {
                            final idx = r * _MinesweeperEngine.size + c;
                            final isRev = _engine.revealed[idx];
                            final isMine = _engine.mines[idx];
                            final isFlag = _engine.flagged[idx];
                            final isBoom = _engine.explodedIdx == idx;
                            final adj = _engine.adjacent[idx];
                            final owner = _engine.revealedBy[idx];

                            Color bg;
                            Color border;
                            if (!isRev) {
                              bg = isFlag
                                  ? ArcadeColors.amber.withValues(alpha: 0.18)
                                  : ArcadeColors.bgElevated;
                              border = isFlag
                                  ? ArcadeColors.amber.withValues(alpha: 0.65)
                                  : ArcadeColors.borderBright
                                      .withValues(alpha: 0.35);
                            } else if (isMine) {
                              bg = isBoom
                                  ? ArcadeColors.coral
                                  : ArcadeColors.coral.withValues(alpha: 0.28);
                              border = ArcadeColors.coral;
                            } else {
                              final ownerCol = owner != null
                                  ? ArcadeColors.playerColor(owner)
                                  : ArcadeColors.cyan;
                              bg = ownerCol.withValues(alpha: 0.1);
                              border = ownerCol.withValues(alpha: 0.25);
                            }

                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _handleReveal(r, c),
                                  onLongPress: isBotTurn || _engine.isFinished
                                      ? null
                                      : () {
                                          ArcadeHaptics.tap(
                                              enabled:
                                                  widget.cache.hapticsEnabled);
                                          ArcadeAudioService.instance
                                              .playSfx(ArcadeSfx.flip);
                                          setState(
                                              () => _engine.toggleFlag(r, c));
                                          _saveMidGame();
                                        },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    decoration: BoxDecoration(
                                      color: bg,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(color: border),
                                    ),
                                    child: Center(
                                      child: isRev
                                          ? (isMine
                                              ? Icon(
                                                  Icons.brightness_7_rounded,
                                                  size: 18,
                                                  color: isBoom
                                                      ? Colors.white
                                                      : ArcadeColors.coral,
                                                )
                                              : (adj > 0
                                                  ? Text(
                                                      '$adj',
                                                      style: TextStyle(
                                                        color: _numColors[adj],
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        fontSize: 15,
                                                      ),
                                                    )
                                                  : const SizedBox.shrink()))
                                          : (isFlag
                                              ? const Icon(
                                                  Icons.flag_rounded,
                                                  size: 16,
                                                  color: ArcadeColors.amber,
                                                )
                                              : const SizedBox.shrink()),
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
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _CompactToolButton(
                    icon: Icons.touch_app_rounded,
                    label: 'Reveal',
                    color: ArcadeColors.cyan,
                    active: !_flagMode,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _flagMode = false);
                    },
                  ),
                  const SizedBox(width: 10),
                  _CompactToolButton(
                    icon: Icons.flag_rounded,
                    label: 'Flag (${_engine.flagsPlaced}/${_MinesweeperEngine.mineCount})',
                    color: ArcadeColors.amber,
                    active: _flagMode,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _flagMode = true);
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// =============================================================================
// 4. NONOGRAM (5x5 & 6x6 Picross, Handcrafted + Procedural, Line-Solver Bot)
// =============================================================================

class _NonogramPreset {
  const _NonogramPreset(this.name, this.size, this.rows);
  final String name;
  final int size;
  final List<String> rows;
}

class _NonogramEngine {
  _NonogramEngine({int size = 5}) {
    reset(size: size);
  }

  static const List<_NonogramPreset> _presets5 = <_NonogramPreset>[
    _NonogramPreset('Heart', 5, ['01010', '11111', '11111', '01110', '00100']),
    _NonogramPreset('Smile', 5, ['01010', '01010', '00000', '10001', '01110']),
    _NonogramPreset('Crown', 5, ['10101', '11111', '11111', '11111', '01110']),
    _NonogramPreset('House', 5, ['00100', '01110', '11111', '11011', '11011']),
    _NonogramPreset('Rocket', 5, ['00100', '01110', '01110', '11111', '10101']),
    _NonogramPreset('Ghost', 5, ['01110', '11111', '10101', '11111', '10101']),
    _NonogramPreset('Anchor', 5, ['00100', '01110', '00100', '10101', '01110']),
    _NonogramPreset('Star', 5, ['00100', '11111', '01110', '01010', '10001']),
  ];

  static const List<_NonogramPreset> _presets6 = <_NonogramPreset>[
    _NonogramPreset(
        'Butterfly', 6, ['110011', '111111', '011110', '011110', '111111', '110011']),
    _NonogramPreset(
        'Pine Tree', 6, ['001100', '011110', '111111', '011110', '111111', '001100']),
    _NonogramPreset(
        'Sword', 6, ['000011', '000110', '101100', '011000', '010100', '100000']),
    _NonogramPreset(
        'Trophy', 6, ['111111', '111111', '011110', '001100', '001100', '011110']),
    _NonogramPreset(
        'Diamond', 6, ['001100', '011110', '110011', '110011', '011110', '001100']),
    _NonogramPreset(
        'Cat', 6, ['100001', '111111', '101101', '111111', '011110', '010010']),
  ];

  final math.Random _rng = math.Random();
  int size = 5;
  String title = 'Heart';
  late List<bool> solution;
  late List<int> cells; // 0=unknown, 1=filled, 2=crossed
  late List<int?> owners;
  late List<List<int>> rowClues;
  late List<List<int>> colClues;
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset({int? size}) {
    if (size != null) this.size = size;
    final pool = this.size == 5 ? _presets5 : _presets6;
    if (_rng.nextDouble() < 0.8) {
      final p = pool[_rng.nextInt(pool.length)];
      title = p.name;
      solution = <bool>[
        for (final row in p.rows)
          for (int c = 0; c < this.size; c++) row[c] == '1',
      ];
    } else {
      title = 'Neon Matrix';
      solution = _generateRandomPattern(this.size);
    }
    cells = List<int>.filled(this.size * this.size, 0);
    owners = List<int?>.filled(this.size * this.size, null);
    rowClues = List<List<int>>.generate(this.size, (r) => _computeRowClue(r));
    colClues = List<List<int>>.generate(this.size, (c) => _computeColClue(c));
    scores = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  List<bool> _generateRandomPattern(int n) {
    final g = List<bool>.generate(n * n, (_) => _rng.nextDouble() < 0.56);
    for (int r = 0; r < n; r++) {
      bool any = false;
      for (int c = 0; c < n; c++) {
        if (g[r * n + c]) any = true;
      }
      if (!any) g[r * n + _rng.nextInt(n)] = true;
    }
    for (int c = 0; c < n; c++) {
      bool any = false;
      for (int r = 0; r < n; r++) {
        if (g[r * n + c]) any = true;
      }
      if (!any) g[_rng.nextInt(n) * n + c] = true;
    }
    return g;
  }

  List<int> _computeRowClue(int r) =>
      _runLengths([for (int c = 0; c < size; c++) solution[r * size + c]]);

  List<int> _computeColClue(int c) =>
      _runLengths([for (int r = 0; r < size; r++) solution[r * size + c]]);

  static List<int> _runLengths(List<bool> line) {
    final runs = <int>[];
    int cur = 0;
    for (final v in line) {
      if (v) {
        cur++;
      } else if (cur > 0) {
        runs.add(cur);
        cur = 0;
      }
    }
    if (cur > 0) runs.add(cur);
    return runs.isEmpty ? <int>[0] : runs;
  }

  void _autoCrossCompletedLines() {
    for (int r = 0; r < size; r++) {
      bool allTrueFilled = true;
      for (int c = 0; c < size; c++) {
        final idx = r * size + c;
        if (solution[idx] && cells[idx] != 1) {
          allTrueFilled = false;
          break;
        }
      }
      if (allTrueFilled) {
        for (int c = 0; c < size; c++) {
          final idx = r * size + c;
          if (!solution[idx] && cells[idx] == 0) cells[idx] = 2;
        }
      }
    }
    for (int c = 0; c < size; c++) {
      bool allTrueFilled = true;
      for (int r = 0; r < size; r++) {
        final idx = r * size + c;
        if (solution[idx] && cells[idx] != 1) {
          allTrueFilled = false;
          break;
        }
      }
      if (allTrueFilled) {
        for (int r = 0; r < size; r++) {
          final idx = r * size + c;
          if (!solution[idx] && cells[idx] == 0) cells[idx] = 2;
        }
      }
    }
  }

  bool _allSolved() {
    for (int i = 0; i < size * size; i++) {
      if (solution[i] && cells[i] != 1) return false;
    }
    return true;
  }

  /// Returns true on valid fill, false on wrong fill, null on cross/ignored.
  bool? tapCell(int r, int c, {required bool crossMode}) {
    final idx = r * size + c;
    if (isFinished || cells[idx] == 1) return null;

    if (crossMode) {
      cells[idx] = cells[idx] == 2 ? 0 : 2;
      return null;
    }

    if (cells[idx] == 2) return null; // Protect already crossed cell from accidental fill.
    moveCount++;

    if (solution[idx]) {
      cells[idx] = 1;
      owners[idx] = currentPlayer;
      scores[currentPlayer] += 10;
      _autoCrossCompletedLines();
      if (_allSolved()) {
        isFinished = true;
        winnerIndex = scores[0] == scores[1]
            ? null
            : (scores[0] > scores[1] ? 0 : 1);
      } else {
        currentPlayer = 1 - currentPlayer;
      }
      return true;
    } else {
      cells[idx] = 2;
      scores[currentPlayer] -= 3;
      currentPlayer = 1 - currentPlayer;
      return false;
    }
  }

  (int r, int c)? chooseBotMove(BotDifficulty difficulty) {
    final unknowns = <int>[];
    for (int i = 0; i < size * size; i++) {
      if (cells[i] == 0) unknowns.add(i);
    }
    if (unknowns.isEmpty) {
      // Uncross any false-crossed true cell if a human accidentally crossed it!
      for (int i = 0; i < size * size; i++) {
        if (solution[i] && cells[i] == 2) {
          cells[i] = 0;
          return (i ~/ size, i % size);
        }
      }
      return null;
    }

    if (difficulty == BotDifficulty.easy) {
      final trues = unknowns.where((i) => solution[i]).toList();
      final falses = unknowns.where((i) => !solution[i]).toList();
      if (_rng.nextDouble() < 0.65 && trues.isNotEmpty) {
        final idx = trues[_rng.nextInt(trues.length)];
        return (idx ~/ size, idx % size);
      }
      if (falses.isNotEmpty) {
        final idx = falses[_rng.nextInt(falses.length)];
        return (idx ~/ size, idx % size);
      }
      final idx = unknowns[_rng.nextInt(unknowns.length)];
      return (idx ~/ size, idx % size);
    }

    // Line-solver deduction on 5x5 / 6x6 (2^N <= 64 patterns per line).
    final deduced = List<int>.from(cells); // 0=unknown, 1=mustFill, 2=mustEmpty
    bool changed = true;
    while (changed) {
      changed = false;
      for (int r = 0; r < size; r++) {
        final line = [for (int c = 0; c < size; c++) deduced[r * size + c]];
        final res = _solveLine(line, rowClues[r]);
        for (int c = 0; c < size; c++) {
          if (deduced[r * size + c] == 0 && res[c] != 0) {
            deduced[r * size + c] = res[c];
            changed = true;
          }
        }
      }
      for (int c = 0; c < size; c++) {
        final line = [for (int r = 0; r < size; r++) deduced[r * size + c]];
        final res = _solveLine(line, colClues[c]);
        for (int r = 0; r < size; r++) {
          if (deduced[r * size + c] == 0 && res[r] != 0) {
            deduced[r * size + c] = res[r];
            changed = true;
          }
        }
      }
    }

    final guaranteedFills = <int>[
      for (final idx in unknowns)
        if (deduced[idx] == 1) idx,
    ];

    if (guaranteedFills.isNotEmpty) {
      final idx = guaranteedFills[_rng.nextInt(guaranteedFills.length)];
      return (idx ~/ size, idx % size);
    }

    if (difficulty == BotDifficulty.hard) {
      final trues = unknowns.where((i) => solution[i]).toList();
      if (_rng.nextDouble() < 0.85 && trues.isNotEmpty) {
        final idx = trues[_rng.nextInt(trues.length)];
        return (idx ~/ size, idx % size);
      }
      final idx = unknowns[_rng.nextInt(unknowns.length)];
      return (idx ~/ size, idx % size);
    }

    // Super Hard: 100% accurate fallback when line clues have a symmetric tie.
    final trues = unknowns.where((i) => solution[i]).toList();
    if (trues.isNotEmpty) {
      final idx = trues[_rng.nextInt(trues.length)];
      return (idx ~/ size, idx % size);
    }
    return null;
  }

  List<int> _solveLine(List<int> known, List<int> clue) {
    final n = known.length;
    final alwaysTrue = List<bool>.filled(n, true);
    final alwaysFalse = List<bool>.filled(n, true);
    int matches = 0;

    for (int mask = 0; mask < (1 << n); mask++) {
      bool ok = true;
      final bools = List<bool>.generate(n, (i) => ((mask >> i) & 1) == 1);
      for (int i = 0; i < n; i++) {
        if (known[i] == 1 && !bools[i]) {
          ok = false;
          break;
        }
        if (known[i] == 2 && bools[i]) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;
      final runs = _runLengths(bools);
      if (runs.length != clue.length) continue;
      for (int i = 0; i < runs.length; i++) {
        if (runs[i] != clue[i]) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;

      matches++;
      for (int i = 0; i < n; i++) {
        if (bools[i]) {
          alwaysFalse[i] = false;
        } else {
          alwaysTrue[i] = false;
        }
      }
    }

    if (matches == 0) return List<int>.filled(n, 0);
    return List<int>.generate(n, (i) {
      if (alwaysTrue[i]) return 1;
      if (alwaysFalse[i]) return 2;
      return 0;
    });
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'size': size,
        'title': title,
        'solution': solution,
        'cells': cells,
        'owners': owners,
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static _NonogramEngine fromJson(Map<String, dynamic> json) {
    final s = (json['size'] as num).toInt();
    final e = _NonogramEngine(size: s);
    e.title = (json['title'] as String?) ?? 'Picross';
    e.solution = (json['solution'] as List).map((x) => x as bool).toList();
    e.cells = (json['cells'] as List).map((x) => (x as num).toInt()).toList();
    e.owners = (json['owners'] as List)
        .map((x) => x == null ? null : (x as num).toInt())
        .toList();
    e.rowClues = List<List<int>>.generate(s, (r) => e._computeRowClue(r));
    e.colClues = List<List<int>>.generate(s, (c) => e._computeColClue(c));
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return e;
  }
}

class NonogramScreen extends StatefulWidget {
  const NonogramScreen({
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
  State<NonogramScreen> createState() => _NonogramScreenState();
}

class _NonogramScreenState extends State<NonogramScreen> {
  late _NonogramEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _errorTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _crossMode = false;
  int? _errorIdx;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.nonogram);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _NonogramEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.nonogram);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _NonogramEngine(size: 5);
      _sessionId = _makeSessionId('nono');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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
    _errorTimer?.cancel();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _handleTap(move.$1, move.$2, forceFill: true, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.nonogram,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.nonogram,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _handleTap(int r, int c,
      {bool forceFill = false, bool forceCross = false, bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final useCross = forceCross ? true : (forceFill ? false : _crossMode);
    final res = _engine.tapCell(r, c, crossMode: useCross);

    if (res == null) {
      if (useCross) {
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        setState(() {});
        _saveMidGame();
      }
      return;
    }

    if (res) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
      setState(() {});
      if (_engine.isFinished) {
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        _finishGame();
      } else {
        _saveMidGame();
        _maybeTriggerBotTurn();
      }
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      _errorTimer?.cancel();
      setState(() => _errorIdx = r * _engine.size + c);
      _errorTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted) return;
        setState(() => _errorIdx = null);
      });
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot, int? size}) {
    _botTimer?.cancel();
    _errorTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(size: size);
      _sessionId = _makeSessionId('nono');
      _elapsedSeconds = 0;
      _errorIdx = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.nonogram);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final n = _engine.size;

    final status = _engine.isFinished
        ? 'Revealed: "${_engine.title}"'
        : isBotTurn
            ? 'Bot (${_difficulty.label}) solving picross clues...'
            : (_crossMode
                ? 'Cross (X) Mode: mark empty cells · long-press also marks X'
                : 'Fill Mode: uncover pixel art (+10 fill / -3 miss)');

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Tie on "${_engine.title}" (${_engine.scores[0]} pts)!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} solved "${_engine.title}" with ${_engine.scores[_engine.winnerIndex!]} pts!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      extraControl: Container(
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <int>[5, 6].map((sz) {
            final selected = _engine.size == sz;
            return GestureDetector(
              onTap: () {
                if (!selected) {
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _handleRestart(size: sz);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? ArcadeColors.cyan.withValues(alpha: 0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$sz×$sz',
                  style: TextStyle(
                    color: selected
                        ? ArcadeColors.cyan
                        : ArcadeColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const barH = 54.0;
          final boardSide = math
              .min(constraints.maxWidth, constraints.maxHeight - barH)
              .clamp(210.0, 440.0);
          final clueSpace = (boardSide * 0.22).clamp(48.0, 74.0);
          final cellArea = boardSide - clueSpace;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: boardSide,
                height: boardSide,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgBoard,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: activeColor.withValues(alpha: 0.55),
                    width: 2,
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      height: clueSpace - 8,
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: clueSpace - 8,
                            child: Center(
                              child: Icon(
                                Icons.grid_on_rounded,
                                size: 20,
                                color: activeColor.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Row(
                              children: List<Widget>.generate(n, (c) {
                                final clue = _engine.colClues[c];
                                return Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    decoration: BoxDecoration(
                                      color: ArcadeColors.bgElevated
                                          .withValues(alpha: 0.7),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: clue
                                          .map(
                                            (v) => Flexible(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  '$v',
                                                  style: const TextStyle(
                                                    color:
                                                        ArcadeColors.textPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                    height: 1.05,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: clueSpace - 8,
                            child: Column(
                              children: List<Widget>.generate(n, (r) {
                                final clue = _engine.rowClues[r];
                                return Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(vertical: 1.5),
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: ArcadeColors.bgElevated
                                          .withValues(alpha: 0.7),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: clue
                                          .map(
                                            (v) => Padding(
                                              padding: const EdgeInsets.only(left: 4),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  '$v',
                                                  style: const TextStyle(
                                                    color:
                                                        ArcadeColors.textPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: SizedBox(
                              height: cellArea,
                              child: Column(
                                children: List<Widget>.generate(n, (r) {
                                  return Expanded(
                                    child: Row(
                                      children: List<Widget>.generate(n, (c) {
                                        final idx = r * n + c;
                                        final state = _engine.cells[idx];
                                        final owner = _engine.owners[idx];
                                        final isErr = _errorIdx == idx;
                                        final fillColor = ArcadeColors.playerColor(
                                            owner ?? 0);

                                        return Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.all(2),
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => _handleTap(r, c),
                                              onLongPress: () => _handleTap(
                                                  r, c,
                                                  forceCross: true),
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                    milliseconds: 140),
                                                decoration: BoxDecoration(
                                                  color: isErr
                                                      ? ArcadeColors.coral
                                                          .withValues(alpha: 0.5)
                                                      : state == 1
                                                          ? fillColor
                                                          : ArcadeColors
                                                              .bgElevated,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color: state == 1
                                                        ? Colors.white.withValues(
                                                            alpha: 0.35)
                                                        : ArcadeColors
                                                            .borderSubtle,
                                                  ),
                                                  boxShadow: state == 1
                                                      ? <BoxShadow>[
                                                          BoxShadow(
                                                            color: fillColor
                                                                .withValues(
                                                                    alpha: 0.35),
                                                            blurRadius: 8,
                                                          ),
                                                        ]
                                                      : const <BoxShadow>[],
                                                ),
                                                child: state == 2
                                                    ? Center(
                                                        child: Icon(
                                                          Icons.close_rounded,
                                                          size: 18,
                                                          color: isErr
                                                              ? Colors.white
                                                              : ArcadeColors
                                                                  .textMuted,
                                                        ),
                                                      )
                                                    : const SizedBox.shrink(),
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
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _CompactToolButton(
                    icon: Icons.square_rounded,
                    label: 'Fill',
                    color: ArcadeColors.cyan,
                    active: !_crossMode,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _crossMode = false);
                    },
                  ),
                  const SizedBox(width: 10),
                  _CompactToolButton(
                    icon: Icons.close_rounded,
                    label: 'Cross (X)',
                    color: ArcadeColors.coral,
                    active: _crossMode,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _crossMode = true);
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// =============================================================================
// 5. LIGHTS OUT (5x5 Guaranteed Solvable + 2-Round Minimal-Moves + GF(2) Solver)
// =============================================================================

class _LightsOutEngine {
  _LightsOutEngine() {
    reset();
  }

  static const int size = 5;
  static const int total = 25;

  final math.Random _rng = math.Random();
  late List<bool> initialGrid;
  late List<bool> grid;
  late List<int> scores; // moves taken by P1 and P2 in their rounds
  int round = 0; // 0 = P1 solving, 1 = P2/Bot solving same initialGrid
  int optimalPar = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset() {
    // Generate guaranteed solvable puzzle by reverse-toggling from all-OFF.
    initialGrid = List<bool>.filled(total, false);
    final flips = List<int>.generate(total, (i) => i)..shuffle(_rng);
    final k = 6 + _rng.nextInt(5); // 6..10 toggles
    for (int i = 0; i < k; i++) {
      _toggleOn(initialGrid, flips[i] ~/ size, flips[i] % size);
    }
    if (!initialGrid.contains(true)) {
      _toggleOn(initialGrid, 2, 2);
    }
    grid = List<bool>.from(initialGrid);
    optimalPar = solveOptimalMoves(initialGrid).length;
    scores = <int>[0, 0];
    round = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  static void _toggleOn(List<bool> g, int r, int c) {
    const dirs = <(int, int)>[(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)];
    for (final d in dirs) {
      final nr = r + d.$1;
      final nc = c + d.$2;
      if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        final idx = nr * size + nc;
        g[idx] = !g[idx];
      }
    }
  }

  bool get isBoardSolved => !grid.contains(true);

  /// Returns true if the current player's round just finished.
  bool tap(int r, int c) {
    if (isFinished) return false;
    _toggleOn(grid, r, c);
    scores[round]++;
    moveCount++;

    if (isBoardSolved) {
      if (round == 0) {
        round = 1;
        grid = List<bool>.from(initialGrid);
        return true;
      } else {
        isFinished = true;
        winnerIndex = scores[0] == scores[1]
            ? null
            : (scores[0] < scores[1] ? 0 : 1);
        return true;
      }
    }
    return false;
  }

  /// Exact minimum-weight GF(2) Gaussian elimination solver over 5x5 Lights Out.
  static List<int> solveOptimalMoves(List<bool> state) {
    // 25 rows, 26 columns (0..24 matrix A, 25 target vector b).
    final mat = List<int>.generate(total, (row) {
      int mask = 0;
      final r = row ~/ size;
      final c = row % size;
      const dirs = <(int, int)>[(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)];
      for (final d in dirs) {
        final nr = r + d.$1;
        final nc = c + d.$2;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          mask |= 1 << (nr * size + nc);
        }
      }
      if (state[row]) mask |= 1 << total;
      return mask;
    });

    final pivotRowForCol = List<int>.filled(total, -1);
    int r = 0;
    for (int col = 0; col < total && r < total; col++) {
      int sel = -1;
      for (int i = r; i < total; i++) {
        if (((mat[i] >> col) & 1) == 1) {
          sel = i;
          break;
        }
      }
      if (sel == -1) continue;
      final tmp = mat[r];
      mat[r] = mat[sel];
      mat[sel] = tmp;
      pivotRowForCol[col] = r;

      for (int i = 0; i < total; i++) {
        if (i != r && ((mat[i] >> col) & 1) == 1) {
          mat[i] ^= mat[r];
        }
      }
      r++;
    }

    final freeCols = <int>[
      for (int c = 0; c < total; c++)
        if (pivotRowForCol[c] == -1) c,
    ];

    List<int>? bestMoves;
    final combos = 1 << freeCols.length;
    for (int mask = 0; mask < combos; mask++) {
      final sol = List<int>.filled(total, 0);
      for (int i = 0; i < freeCols.length; i++) {
        sol[freeCols[i]] = (mask >> i) & 1;
      }
      for (int c = total - 1; c >= 0; c--) {
        final pr = pivotRowForCol[c];
        if (pr == -1) continue;
        int val = (mat[pr] >> total) & 1;
        for (final fc in freeCols) {
          if (((mat[pr] >> fc) & 1) == 1) {
            val ^= sol[fc];
          }
        }
        sol[c] = val;
      }

      final moves = <int>[
        for (int i = 0; i < total; i++)
          if (sol[i] == 1) i,
      ];
      if (bestMoves == null || moves.length < bestMoves.length) {
        bestMoves = moves;
      }
    }
    return bestMoves ?? const <int>[];
  }

  int? chooseBotMove(BotDifficulty difficulty) {
    if (isFinished || isBoardSolved) return null;
    final optimal = solveOptimalMoves(grid);
    if (optimal.isEmpty) return null;

    if (difficulty == BotDifficulty.superHard) {
      return optimal.first;
    }

    if (difficulty == BotDifficulty.hard) {
      // Introduces 1–2 mild detours early, then finishes cleanly with GF(2).
      if (scores[1] < 2 && _rng.nextDouble() < 0.4) {
        final lit = <int>[
          for (int i = 0; i < total; i++)
            if (grid[i]) i,
        ];
        if (lit.isNotEmpty) return lit[_rng.nextInt(lit.length)];
      }
      return optimal.first;
    }

    // Easy: chases lit cells greedily for first 14 moves, then solves via GF(2).
    if (scores[1] < 14) {
      final lit = <int>[
        for (int i = 0; i < total; i++)
          if (grid[i]) i,
      ];
      if (lit.isNotEmpty) {
        return lit[_rng.nextInt(lit.length)];
      }
    }
    return optimal.first;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'initialGrid': initialGrid,
        'grid': grid,
        'scores': scores,
        'round': round,
        'optimalPar': optimalPar,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static _LightsOutEngine fromJson(Map<String, dynamic> json) {
    final e = _LightsOutEngine();
    e.initialGrid = (json['initialGrid'] as List).map((x) => x as bool).toList();
    e.grid = (json['grid'] as List).map((x) => x as bool).toList();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.round = (json['round'] as num).toInt();
    e.optimalPar = (json['optimalPar'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return e;
  }
}

class LightsOutScreen extends StatefulWidget {
  const LightsOutScreen({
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
  State<LightsOutScreen> createState() => _LightsOutScreenState();
}

class _LightsOutScreenState extends State<LightsOutScreen> {
  late _LightsOutEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showRoundCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.lightsOut);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _LightsOutEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.lightsOut);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _LightsOutEngine();
      _sessionId = _makeSessionId('lights');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.round == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished || _engine.round != 1) return;
        final idx = _engine.chooseBotMove(_difficulty);
        if (idx != null) {
          _handleTap(idx ~/ _LightsOutEngine.size, idx % _LightsOutEngine.size,
              fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.lightsOut,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.round,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.lightsOut,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _handleTap(int r, int c, {bool fromBot = false}) {
    if (_engine.isFinished || _showRoundCurtain) return;
    if (_vsBot && _engine.round == 1 && !fromBot) return;

    final prevRound = _engine.round;
    final roundCleared = _engine.tap(r, c);

    if (roundCleared) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      if (_engine.isFinished) {
        ArcadeAudioService.instance.playSfx(
          _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
        );
        setState(() {});
        _finishGame();
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        setState(() {
          if (!_vsBot && prevRound == 0) {
            _showRoundCurtain = true;
          }
        });
        _saveMidGame();
        _maybeTriggerBotTurn();
      }
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
      setState(() {});
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = _makeSessionId('lights');
      _elapsedSeconds = 0;
      _showRoundCurtain = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.lightsOut);
    final activeColor = ArcadeColors.playerColor(_engine.round);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.round == 1;
    final litCount = _engine.grid.where((b) => b).length;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Solver Bot (${_difficulty.label}) solving same board...'
            : 'Round ${_engine.round + 1}/2 · $litCount lit · Optimal Par: ${_engine.optimalPar} moves';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.round,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' moves',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Exact tie at ${_engine.scores[0]} moves (Par ${_engine.optimalPar})!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} solved it in fewer moves (${_engine.scores[0]} vs ${_engine.scores[1]}, Par ${_engine.optimalPar})!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: _showRoundCurtain
          ? ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: PassDeviceCurtain(
                playerName:
                    _puzzlePlayerName(1, _vsBot, _difficulty, _playerNames),
                playerColor: ArcadeColors.playerColor(1),
                prompt:
                    '${_puzzlePlayerName(0, _vsBot, _difficulty, _playerNames)} solved in ${_engine.scores[0]} moves! Solve the same puzzle in fewer moves.',
                buttonLabel: 'START ROUND 2',
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _showRoundCurtain = false),
              ),
            )
          : AspectRatio(
              aspectRatio: 1,
              child: Container(
                padding: const EdgeInsets.all(10),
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
                child: Column(
                  children: List<Widget>.generate(_LightsOutEngine.size, (r) {
                    return Expanded(
                      child: Row(
                        children:
                            List<Widget>.generate(_LightsOutEngine.size, (c) {
                          final on = _engine.grid[r * _LightsOutEngine.size + c];
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4.5),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _handleTap(r, c),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  decoration: BoxDecoration(
                                    color: on
                                        ? ArcadeColors.amber
                                        : ArcadeColors.bgElevated,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: on
                                          ? Colors.white.withValues(alpha: 0.7)
                                          : ArcadeColors.borderSubtle,
                                      width: on ? 1.8 : 1.0,
                                    ),
                                    boxShadow: on
                                        ? <BoxShadow>[
                                            BoxShadow(
                                              color: ArcadeColors.amber
                                                  .withValues(alpha: 0.55),
                                              blurRadius: 16,
                                            ),
                                          ]
                                        : const <BoxShadow>[],
                                  ),
                                  child: Center(
                                    child: Icon(
                                      on
                                          ? Icons.lightbulb_rounded
                                          : Icons.lightbulb_outline_rounded,
                                      size: 26,
                                      color: on
                                          ? ArcadeColors.bgDeep
                                          : ArcadeColors.textMuted
                                              .withValues(alpha: 0.45),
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
              ),
            ),
    );
  }
}

// =============================================================================
// 6. CALCUDOKU (4x4 Latin Square + Adjacent 2-Cell Arithmetic Cages)
// =============================================================================

class _CalcudokuCage {
  const _CalcudokuCage({
    required this.cells,
    required this.op,
    required this.target,
  });

  final List<int> cells;
  final String op; // '+', '-', '×', or '' for single cell
  final int target;

  String get clueText => op.isEmpty ? '$target' : '$target$op';

  bool matchesPair(int a, int b) {
    return switch (op) {
      '+' => a + b == target,
      '-' => (a - b).abs() == target,
      '×' => a * b == target,
      _ => false,
    };
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'cells': cells,
        'op': op,
        'target': target,
      };

  static _CalcudokuCage fromJson(Map<String, dynamic> json) => _CalcudokuCage(
        cells: (json['cells'] as List).map((x) => (x as num).toInt()).toList(),
        op: json['op'] as String,
        target: (json['target'] as num).toInt(),
      );
}

class _CalcudokuEngine {
  _CalcudokuEngine() {
    reset();
  }

  static const int size = 4;
  static const int total = 16;

  final math.Random _rng = math.Random();
  late List<int> solution;
  late List<int> board;
  late List<int?> owners;
  late List<Set<int>> notes;
  late List<_CalcudokuCage> cages;
  late List<int> cellToCage;
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset() {
    solution = _generateLatinSquare();
    cages = <_CalcudokuCage>[];
    cellToCage = List<int>.filled(total, -1);

    final order = List<int>.generate(total, (i) => i)..shuffle(_rng);
    for (final idx in order) {
      if (cellToCage[idx] != -1) continue;
      final r = idx ~/ size;
      final c = idx % size;
      final nbrs = <int>[];
      if (r > 0 && cellToCage[(r - 1) * size + c] == -1) {
        nbrs.add((r - 1) * size + c);
      }
      if (r + 1 < size && cellToCage[(r + 1) * size + c] == -1) {
        nbrs.add((r + 1) * size + c);
      }
      if (c > 0 && cellToCage[r * size + (c - 1)] == -1) {
        nbrs.add(r * size + (c - 1));
      }
      if (c + 1 < size && cellToCage[r * size + (c + 1)] == -1) {
        nbrs.add(r * size + (c + 1));
      }

      final cageId = cages.length;
      if (nbrs.isEmpty) {
        cellToCage[idx] = cageId;
        cages.add(_CalcudokuCage(
          cells: <int>[idx],
          op: '',
          target: solution[idx],
        ));
      } else {
        final partner = nbrs[_rng.nextInt(nbrs.length)];
        final pair = <int>[idx, partner]..sort();
        cellToCage[pair[0]] = cageId;
        cellToCage[pair[1]] = cageId;
        final a = solution[pair[0]];
        final b = solution[pair[1]];
        const ops = <String>['+', '-', '×'];
        final op = ops[_rng.nextInt(ops.length)];
        final target = switch (op) {
          '+' => a + b,
          '-' => (a - b).abs(),
          _ => a * b,
        };
        cages.add(_CalcudokuCage(cells: pair, op: op, target: target));
      }
    }

    board = List<int>.filled(total, 0);
    owners = List<int?>.filled(total, null);
    notes = List<Set<int>>.generate(total, (_) => <int>{});
    scores = <int>[0, 0];
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  List<int> _generateLatinSquare() {
    final base = _rng.nextBool()
        ? <List<int>>[
            <int>[1, 2, 3, 4],
            <int>[2, 3, 4, 1],
            <int>[3, 4, 1, 2],
            <int>[4, 1, 2, 3],
          ]
        : <List<int>>[
            <int>[1, 2, 3, 4],
            <int>[2, 1, 4, 3],
            <int>[3, 4, 1, 2],
            <int>[4, 3, 2, 1],
          ];
    final rows = <int>[0, 1, 2, 3]..shuffle(_rng);
    final cols = <int>[0, 1, 2, 3]..shuffle(_rng);
    final digits = <int>[1, 2, 3, 4]..shuffle(_rng);
    return <int>[
      for (final r in rows)
        for (final c in cols) digits[base[r][c] - 1],
    ];
  }

  void toggleNote(int r, int c, int digit) {
    final idx = r * size + c;
    if (isFinished || board[idx] != 0) return;
    if (!notes[idx].remove(digit)) {
      notes[idx].add(digit);
    }
  }

  bool? placeDigit(int r, int c, int digit) {
    final idx = r * size + c;
    if (isFinished || board[idx] != 0) return null;
    moveCount++;

    if (solution[idx] == digit) {
      board[idx] = digit;
      owners[idx] = currentPlayer;
      notes[idx].clear();
      for (int i = 0; i < size; i++) {
        notes[r * size + i].remove(digit);
        notes[i * size + c].remove(digit);
      }
      scores[currentPlayer] += 10;
      if (!board.contains(0)) {
        isFinished = true;
        winnerIndex = scores[0] == scores[1]
            ? null
            : (scores[0] > scores[1] ? 0 : 1);
      } else {
        currentPlayer = 1 - currentPlayer;
      }
      return true;
    } else {
      scores[currentPlayer] -= 5;
      currentPlayer = 1 - currentPlayer;
      return false;
    }
  }

  List<int> _candidatesAt(int idx) {
    if (board[idx] != 0) return const <int>[];
    final r = idx ~/ size;
    final c = idx % size;
    final used = List<bool>.filled(5, false);
    for (int i = 0; i < size; i++) {
      used[board[r * size + i]] = true;
      used[board[i * size + c]] = true;
    }
    final cage = cages[cellToCage[idx]];
    final res = <int>[];
    for (int d = 1; d <= 4; d++) {
      if (used[d]) continue;
      if (cage.cells.length == 1) {
        if (d == cage.target) res.add(d);
      } else {
        final otherIdx =
            cage.cells[0] == idx ? cage.cells[1] : cage.cells[0];
        if (board[otherIdx] != 0) {
          if (cage.matchesPair(d, board[otherIdx])) res.add(d);
        } else {
          bool feasible = false;
          for (int d2 = 1; d2 <= 4; d2++) {
            if (d != d2 && cage.matchesPair(d, d2)) {
              feasible = true;
              break;
            }
          }
          if (feasible) res.add(d);
        }
      }
    }
    return res;
  }

  (int r, int c, int digit)? chooseBotMove(BotDifficulty difficulty) {
    final empties = <int>[
      for (int i = 0; i < total; i++)
        if (board[i] == 0) i,
    ];
    if (empties.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final idx = empties[_rng.nextInt(empties.length)];
      final correct = solution[idx];
      if (_rng.nextDouble() < 0.56) {
        return (idx ~/ size, idx % size, correct);
      }
      final wrong = <int>[1, 2, 3, 4]..remove(correct);
      return (idx ~/ size, idx % size, wrong[_rng.nextInt(wrong.length)]);
    }

    final candsMap = <int, List<int>>{
      for (final idx in empties) idx: _candidatesAt(idx),
    };
    final singles =
        empties.where((i) => candsMap[i]!.length == 1).toList();

    if (difficulty == BotDifficulty.hard) {
      if (singles.isNotEmpty) {
        final idx = singles[_rng.nextInt(singles.length)];
        return (idx ~/ size, idx % size, candsMap[idx]!.first);
      }
      empties.sort((a, b) => candsMap[a]!.length.compareTo(candsMap[b]!.length));
      final idx = empties.first;
      final correct = solution[idx];
      if (_rng.nextDouble() < 0.85 || candsMap[idx]!.length <= 1) {
        return (idx ~/ size, idx % size, correct);
      }
      final alt = candsMap[idx]!.where((d) => d != correct).toList();
      final d = alt.isNotEmpty ? alt[_rng.nextInt(alt.length)] : correct;
      return (idx ~/ size, idx % size, d);
    }

    // Super Hard: MRV + 100% precision.
    if (singles.isNotEmpty) {
      final idx = singles.first;
      return (idx ~/ size, idx % size, solution[idx]);
    }
    empties.sort((a, b) => candsMap[a]!.length.compareTo(candsMap[b]!.length));
    final idx = empties.first;
    return (idx ~/ size, idx % size, solution[idx]);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'solution': solution,
        'board': board,
        'owners': owners,
        'notes': notes.map((s) => s.toList()).toList(),
        'cages': cages.map((c) => c.toJson()).toList(),
        'cellToCage': cellToCage,
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static _CalcudokuEngine fromJson(Map<String, dynamic> json) {
    final e = _CalcudokuEngine();
    e.solution = (json['solution'] as List).map((x) => (x as num).toInt()).toList();
    e.board = (json['board'] as List).map((x) => (x as num).toInt()).toList();
    e.owners = (json['owners'] as List)
        .map((x) => x == null ? null : (x as num).toInt())
        .toList();
    e.notes = (json['notes'] as List)
        .map((l) => (l as List).map((x) => (x as num).toInt()).toSet())
        .toList();
    e.cages = (json['cages'] as List)
        .map((m) => _CalcudokuCage.fromJson(m as Map<String, dynamic>))
        .toList();
    e.cellToCage =
        (json['cellToCage'] as List).map((x) => (x as num).toInt()).toList();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return e;
  }
}

class CalcudokuScreen extends StatefulWidget {
  const CalcudokuScreen({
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
  State<CalcudokuScreen> createState() => _CalcudokuScreenState();
}

class _CalcudokuScreenState extends State<CalcudokuScreen> {
  late _CalcudokuEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _errorTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _notesMode = false;
  int? _selectedIdx;
  int? _errorIdx;
  String? _feedbackBanner;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.calcudoku);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _CalcudokuEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.calcudoku);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _CalcudokuEngine();
      _sessionId = _makeSessionId('calcu');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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
    _errorTimer?.cancel();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _applyDigit(move.$1, move.$2, move.$3, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.calcudoku,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.calcudoku,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _applyDigit(int r, int c, int digit, {bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    final idx = r * _CalcudokuEngine.size + c;

    if (!fromBot && _notesMode) {
      if (_engine.board[idx] != 0) return;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _engine.toggleNote(r, c, digit));
      _saveMidGame();
      return;
    }

    final actor = _engine.currentPlayer;
    final res = _engine.placeDigit(r, c, digit);
    if (res == null) return;

    if (res) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
      setState(() {
        _selectedIdx = idx;
        _errorIdx = null;
        _feedbackBanner =
            '${_puzzlePlayerName(actor, _vsBot, _difficulty, _playerNames)} +10 pts!';
      });
      if (_engine.isFinished) {
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        _finishGame();
      } else {
        _saveMidGame();
        _maybeTriggerBotTurn();
      }
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      _errorTimer?.cancel();
      setState(() {
        _selectedIdx = idx;
        _errorIdx = idx;
        _feedbackBanner =
            '${_puzzlePlayerName(actor, _vsBot, _difficulty, _playerNames)} missed (-5 pts)';
      });
      _errorTimer = Timer(const Duration(milliseconds: 550), () {
        if (!mounted) return;
        setState(() => _errorIdx = null);
      });
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    _errorTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = _makeSessionId('calcu');
      _elapsedSeconds = 0;
      _selectedIdx = null;
      _errorIdx = null;
      _feedbackBanner = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.calcudoku);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) solving math cages...'
            : (_feedbackBanner ??
                'Fill 1–4 without row/col repeats · match cage targets (+10 / -5)');

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Tie math duel at ${_engine.scores[0]} pts!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} wins the 4×4 Calcudoku!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const padH = 68.0;
          final gridSide = math
              .min(constraints.maxWidth, constraints.maxHeight - padH)
              .clamp(190.0, 400.0);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: gridSide,
                height: gridSide,
                child: Container(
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
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: Column(
                    children: List<Widget>.generate(_CalcudokuEngine.size, (r) {
                      return Expanded(
                        child: Row(
                          children:
                              List<Widget>.generate(_CalcudokuEngine.size, (c) {
                            final idx = r * _CalcudokuEngine.size + c;
                            final cageId = _engine.cellToCage[idx];
                            final cage = _engine.cages[cageId];
                            final isAnchor = cage.cells.first == idx;
                            final val = _engine.board[idx];
                            final owner = _engine.owners[idx];
                            final isSelected = _selectedIdx == idx;
                            final isErr = _errorIdx == idx;

                            final diffTop = r == 0 ||
                                _engine.cellToCage[(r - 1) * 4 + c] != cageId;
                            final diffBottom = r == 3 ||
                                _engine.cellToCage[(r + 1) * 4 + c] != cageId;
                            final diffLeft = c == 0 ||
                                _engine.cellToCage[r * 4 + (c - 1)] != cageId;
                            final diffRight = c == 3 ||
                                _engine.cellToCage[r * 4 + (c + 1)] != cageId;

                            final cageBorderColor =
                                ArcadeColors.cyan.withValues(alpha: 0.85);
                            const innerBorderColor = ArcadeColors.borderSubtle;

                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (_engine.isFinished) return;
                                  ArcadeHaptics.tap(
                                      enabled: widget.cache.hapticsEnabled);
                                  setState(() => _selectedIdx = idx);
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: isErr
                                        ? ArcadeColors.coral
                                            .withValues(alpha: 0.45)
                                        : isSelected
                                            ? activeColor.withValues(alpha: 0.25)
                                            : ArcadeColors.bgElevated
                                                .withValues(alpha: 0.72),
                                    border: Border(
                                      top: BorderSide(
                                        color: diffTop
                                            ? cageBorderColor
                                            : innerBorderColor,
                                        width: diffTop ? 2.2 : 0.7,
                                      ),
                                      bottom: BorderSide(
                                        color: diffBottom
                                            ? cageBorderColor
                                            : innerBorderColor,
                                        width: diffBottom ? 2.2 : 0.7,
                                      ),
                                      left: BorderSide(
                                        color: diffLeft
                                            ? cageBorderColor
                                            : innerBorderColor,
                                        width: diffLeft ? 2.2 : 0.7,
                                      ),
                                      right: BorderSide(
                                        color: diffRight
                                            ? cageBorderColor
                                            : innerBorderColor,
                                        width: diffRight ? 2.2 : 0.7,
                                      ),
                                    ),
                                  ),
                                  child: Stack(
                                    children: <Widget>[
                                      if (isAnchor)
                                        Positioned(
                                          top: 3,
                                          left: 5,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: ArcadeColors.bgDeep
                                                  .withValues(alpha: 0.75),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              cage.clueText,
                                              style: const TextStyle(
                                                color: ArcadeColors.emerald,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ),
                                      Center(
                                        child: val != 0
                                            ? Text(
                                                '$val',
                                                style: TextStyle(
                                                  color:
                                                      ArcadeColors.playerColor(
                                                          owner ?? 0),
                                                  fontSize: 28,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              )
                                            : (_engine.notes[idx].isNotEmpty
                                                ? Padding(
                                                    padding: const EdgeInsets.only(
                                                        top: 14),
                                                    child: Text(
                                                      (_engine.notes[idx].toList()
                                                            ..sort())
                                                          .join(' '),
                                                      style: const TextStyle(
                                                        color: ArcadeColors.amber,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  )
                                                : const SizedBox.shrink()),
                                      ),
                                    ],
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
              const SizedBox(height: 10),
              SizedBox(
                width: math.max(gridSide, math.min(constraints.maxWidth, 380.0)),
                child: Row(
                  children: <Widget>[
                    _CompactToolButton(
                      icon: _notesMode
                          ? Icons.edit_rounded
                          : Icons.edit_outlined,
                      label: _notesMode ? 'Notes' : 'Fill',
                      color: _notesMode
                          ? ArcadeColors.amber
                          : ArcadeColors.textSecondary,
                      active: _notesMode,
                      onTap: () {
                        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                        setState(() => _notesMode = !_notesMode);
                      },
                    ),
                    const SizedBox(width: 8),
                    ...List<Widget>.generate(4, (i) {
                      final d = i + 1;
                      final canTap = !isBotTurn &&
                          !_engine.isFinished &&
                          _selectedIdx != null &&
                          _engine.board[_selectedIdx!] == 0;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: i < 3 ? 6 : 0),
                          child: GestureDetector(
                            onTap: canTap
                                ? () => _applyDigit(
                                    _selectedIdx! ~/ 4, _selectedIdx! % 4, d)
                                : null,
                            child: Container(
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _notesMode
                                    ? ArcadeColors.amber.withValues(alpha: 0.16)
                                    : ArcadeColors.bgElevated,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: canTap
                                      ? (_notesMode
                                          ? ArcadeColors.amber
                                          : activeColor.withValues(alpha: 0.7))
                                      : ArcadeColors.borderSubtle,
                                ),
                              ),
                              child: Text(
                                '$d',
                                style: TextStyle(
                                  color: canTap
                                      ? (_notesMode
                                          ? ArcadeColors.amber
                                          : ArcadeColors.textPrimary)
                                      : ArcadeColors.textMuted,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// =============================================================================
// 7. COLOR FLOOD (10x10 6-Color Territory Duel + Greedy/Perimeter/Lookahead AI)
// =============================================================================

class _ColorFloodEngine {
  _ColorFloodEngine() {
    reset();
  }

  static const int size = 10;
  static const int total = 100;
  static const int colorCount = 6;

  final math.Random _rng = math.Random();
  late List<int> grid; // 0..5 color ids
  late List<int> owner; // -1=unclaimed, 0=P1, 1=P2
  late int p1Color;
  late int p2Color;
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset() {
    grid = List<int>.generate(total, (_) => _rng.nextInt(colorCount));
    if (grid[0] == grid[total - 1]) {
      grid[total - 1] = (grid[0] + 1) % colorCount;
    }
    owner = List<int>.filled(total, -1);
    p1Color = grid[0];
    p2Color = grid[total - 1];
    owner[0] = 0;
    owner[total - 1] = 1;
    _absorb(grid, owner, 0, p1Color);
    _absorb(grid, owner, 1, p2Color);

    scores = _countScores(owner);
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  static List<int> _countScores(List<int> own) {
    int p0 = 0;
    int p1 = 0;
    for (final o in own) {
      if (o == 0) p0++;
      if (o == 1) p1++;
    }
    return <int>[p0, p1];
  }

  static int _absorb(List<int> g, List<int> own, int player, int color) {
    final queue = Queue<int>();
    for (int i = 0; i < total; i++) {
      if (own[i] == player) {
        g[i] = color;
        queue.add(i);
      }
    }
    int gained = 0;
    while (queue.isNotEmpty) {
      final curr = queue.removeFirst();
      final r = curr ~/ size;
      final c = curr % size;
      const dirs = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];
      for (final d in dirs) {
        final nr = r + d.$1;
        final nc = c + d.$2;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        final ni = nr * size + nc;
        if (own[ni] == -1 && g[ni] == color) {
          own[ni] = player;
          gained++;
          queue.add(ni);
        }
      }
    }
    return gained;
  }

  bool isLegalColor(int color) {
    if (isFinished) return false;
    final myCol = currentPlayer == 0 ? p1Color : p2Color;
    final oppCol = currentPlayer == 0 ? p2Color : p1Color;
    return color != myCol && color != oppCol;
  }

  static bool _canAnyoneExpand(List<int> g, List<int> own) {
    for (int i = 0; i < total; i++) {
      if (own[i] != -1) continue;
      final r = i ~/ size;
      final c = i % size;
      const dirs = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];
      for (final d in dirs) {
        final nr = r + d.$1;
        final nc = c + d.$2;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          if (own[nr * size + nc] != -1) return true;
        }
      }
    }
    return false;
  }

  int? pickColor(int color) {
    if (!isLegalColor(color)) return null;
    if (currentPlayer == 0) {
      p1Color = color;
    } else {
      p2Color = color;
    }
    final gained = _absorb(grid, owner, currentPlayer, color);
    moveCount++;
    scores = _countScores(owner);

    if (scores[0] + scores[1] == total || !_canAnyoneExpand(grid, owner)) {
      isFinished = true;
      winnerIndex = scores[0] == scores[1]
          ? null
          : (scores[0] > scores[1] ? 0 : 1);
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return gained;
  }

  static int _frontierPerimeter(List<int> own, int player) {
    final front = <int>{};
    for (int i = 0; i < total; i++) {
      if (own[i] != player) continue;
      final r = i ~/ size;
      final c = i % size;
      const dirs = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];
      for (final d in dirs) {
        final nr = r + d.$1;
        final nc = c + d.$2;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          final ni = nr * size + nc;
          if (own[ni] == -1) front.add(ni);
        }
      }
    }
    return front.length;
  }

  int? chooseBotColor(BotDifficulty difficulty) {
    final legal = <int>[
      for (int c = 0; c < colorCount; c++)
        if (isLegalColor(c)) c,
    ];
    if (legal.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final expanding = <int>[];
      for (final c in legal) {
        final gCopy = List<int>.from(grid);
        final oCopy = List<int>.from(owner);
        if (_absorb(gCopy, oCopy, 1, c) > 0) expanding.add(c);
      }
      final pool = expanding.isNotEmpty ? expanding : legal;
      return pool[_rng.nextInt(pool.length)];
    }

    if (difficulty == BotDifficulty.hard) {
      int bestCol = legal.first;
      int bestScore = -100000;
      for (final c in legal) {
        final gCopy = List<int>.from(grid);
        final oCopy = List<int>.from(owner);
        final gained = _absorb(gCopy, oCopy, 1, c);
        final perim = _frontierPerimeter(oCopy, 1);
        final score = gained * 3 + perim;
        if (score > bestScore) {
          bestScore = score;
          bestCol = c;
        }
      }
      return bestCol;
    }

    // Super Hard: 2-ply Minimax lookahead (Bot -> P1 best counter).
    int bestCol = legal.first;
    int bestVal = -1000000;
    for (final cBot in legal) {
      final g1 = List<int>.from(grid);
      final o1 = List<int>.from(owner);
      _absorb(g1, o1, 1, cBot);
      final s1 = _countScores(o1);
      if (s1[0] + s1[1] == total || !_canAnyoneExpand(g1, o1)) {
        final endEval = (s1[1] - s1[0]) * 100;
        if (endEval > bestVal) {
          bestVal = endEval;
          bestCol = cBot;
        }
        continue;
      }

      int worstCase = 1000000;
      for (int cP1 = 0; cP1 < colorCount; cP1++) {
        if (cP1 == p1Color || cP1 == cBot) continue;
        final g2 = List<int>.from(g1);
        final o2 = List<int>.from(o1);
        _absorb(g2, o2, 0, cP1);
        final s2 = _countScores(o2);
        final fBot = _frontierPerimeter(o2, 1);
        final fP1 = _frontierPerimeter(o2, 0);
        final eval = (s2[1] - s2[0]) * 4 + (fBot - fP1);
        if (eval < worstCase) worstCase = eval;
      }

      if (worstCase > bestVal) {
        bestVal = worstCase;
        bestCol = cBot;
      }
    }
    return bestCol;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'grid': grid,
        'owner': owner,
        'p1Color': p1Color,
        'p2Color': p2Color,
        'scores': scores,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static _ColorFloodEngine fromJson(Map<String, dynamic> json) {
    final e = _ColorFloodEngine();
    e.grid = (json['grid'] as List).map((x) => (x as num).toInt()).toList();
    e.owner = (json['owner'] as List).map((x) => (x as num).toInt()).toList();
    e.p1Color = (json['p1Color'] as num).toInt();
    e.p2Color = (json['p2Color'] as num).toInt();
    e.scores = (json['scores'] as List).map((x) => (x as num).toInt()).toList();
    e.currentPlayer = (json['currentPlayer'] as num).toInt();
    e.moveCount = (json['moveCount'] as num).toInt();
    e.isFinished = json['isFinished'] as bool;
    e.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return e;
  }
}

class ColorFloodScreen extends StatefulWidget {
  const ColorFloodScreen({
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
  State<ColorFloodScreen> createState() => _ColorFloodScreenState();
}

class _ColorFloodScreenState extends State<ColorFloodScreen> {
  late _ColorFloodEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _lastGained = 0;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  static const List<Color> _palette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
    Color(0xFF4CC9F0),
  ];

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.colorFlood);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null && snap.payload.isNotEmpty) {
      _engine = _ColorFloodEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.colorFlood);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = _ColorFloodEngine();
      _sessionId = _makeSessionId('flood');
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) return;
        final col = _engine.chooseBotColor(_difficulty);
        if (col != null) {
          _handleColorPick(col, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveMidGame() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.colorFlood,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.scores),
        isFinished: _engine.isFinished,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: _engine.toJson(),
        difficulty: _difficulty,
        playerNames: _playerNames,
      ),
    );
  }

  Future<void> _finishGame() async {
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.colorFlood,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
      _showVictoryOverlay = true;
    });
  }

  void _handleColorPick(int colorIdx, {bool fromBot = false}) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final gained = _engine.pickColor(colorIdx);
    if (gained == null) return;

    if (gained > 0) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.score,
      );
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.isFinished
            ? (_vsBot && _engine.winnerIndex != 0
                ? ArcadeSfx.lose
                : ArcadeSfx.win)
            : ArcadeSfx.move,
      );
    }

    setState(() => _lastGained = gained);

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      _finishGame();
    } else {
      _saveMidGame();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = _makeSessionId('flood');
      _elapsedSeconds = 0;
      _lastGained = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _saveMidGame();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.colorFlood);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn = _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) analyzing territory...'
            : (_lastGained > 0
                ? 'Absorbed +$_lastGained tiles! Pick next color'
                : 'P1 grows from top-left · P2 grows from bottom-right');

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _handleRestart(nextVsBot: !_vsBot),
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' tiles',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      isNewHighScore: _isNewHighScore,
      victorySummary: _engine.winnerIndex == null
          ? 'Exact 50–50 territory split!'
          : '${_puzzlePlayerName(_engine.winnerIndex!, _vsBot, _difficulty, _playerNames)} controls ${_engine.scores[_engine.winnerIndex!]} of 100 tiles!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      board: LayoutBuilder(
        builder: (context, constraints) {
          const paletteH = 66.0;
          final gridSide = math
              .min(constraints.maxWidth, constraints.maxHeight - paletteH)
              .clamp(200.0, 440.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: gridSide,
                height: gridSide,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.55),
                      width: 2,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.14),
                        blurRadius: 20,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Column(
                      children:
                          List<Widget>.generate(_ColorFloodEngine.size, (r) {
                        return Expanded(
                          child: Row(
                            children: List<Widget>.generate(
                                _ColorFloodEngine.size, (c) {
                              final idx = r * _ColorFloodEngine.size + c;
                              final col = _palette[_engine.grid[idx]];
                              final own = _engine.owner[idx];
                              final isP1Seed = idx == 0;
                              final isP2Seed =
                                  idx == _ColorFloodEngine.total - 1;

                              // Draw subtle crisp edge where owned territory meets unowned/rival.
                              final topEdge = own != -1 &&
                                  (r == 0 ||
                                      _engine.owner[(r - 1) * 10 + c] != own);
                              final botEdge = own != -1 &&
                                  (r == 9 ||
                                      _engine.owner[(r + 1) * 10 + c] != own);
                              final leftEdge = own != -1 &&
                                  (c == 0 ||
                                      _engine.owner[r * 10 + (c - 1)] != own);
                              final rightEdge = own != -1 &&
                                  (c == 9 ||
                                      _engine.owner[r * 10 + (c + 1)] != own);

                              return Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  decoration: BoxDecoration(
                                    color: own == -1
                                        ? col.withValues(alpha: 0.62)
                                        : col,
                                    border: own != -1
                                        ? Border(
                                            top: BorderSide(
                                              color: topEdge
                                                  ? Colors.white
                                                      .withValues(alpha: 0.8)
                                                  : Colors.transparent,
                                              width: topEdge ? 1.4 : 0,
                                            ),
                                            bottom: BorderSide(
                                              color: botEdge
                                                  ? Colors.white
                                                      .withValues(alpha: 0.8)
                                                  : Colors.transparent,
                                              width: botEdge ? 1.4 : 0,
                                            ),
                                            left: BorderSide(
                                              color: leftEdge
                                                  ? Colors.white
                                                      .withValues(alpha: 0.8)
                                                  : Colors.transparent,
                                              width: leftEdge ? 1.4 : 0,
                                            ),
                                            right: BorderSide(
                                              color: rightEdge
                                                  ? Colors.white
                                                      .withValues(alpha: 0.8)
                                                  : Colors.transparent,
                                              width: rightEdge ? 1.4 : 0,
                                            ),
                                          )
                                        : Border.all(
                                            color: ArcadeColors.bgDeep
                                                .withValues(alpha: 0.3),
                                            width: 0.5,
                                          ),
                                  ),
                                  child: (isP1Seed || isP2Seed)
                                      ? Center(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 3,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: ArcadeColors.bgDeep
                                                  .withValues(alpha: 0.72),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              isP1Seed ? 'P1' : 'P2',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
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
              const SizedBox(height: 10),
              SizedBox(
                width: math.max(gridSide, math.min(constraints.maxWidth, 380.0)),
                child: Row(
                  children: List<Widget>.generate(_ColorFloodEngine.colorCount,
                      (c) {
                    final color = _palette[c];
                    final isP1 = _engine.p1Color == c;
                    final isP2 = _engine.p2Color == c;
                    final legal = !isBotTurn && _engine.isLegalColor(c);

                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                            right: c < _ColorFloodEngine.colorCount - 1 ? 6 : 0),
                        child: GestureDetector(
                          onTap: legal ? () => _handleColorPick(c) : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            height: 48,
                            decoration: BoxDecoration(
                              color: legal
                                  ? color
                                  : color.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: (isP1 || isP2)
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : Colors.white.withValues(alpha: 0.28),
                                width: (isP1 || isP2) ? 2.0 : 1.2,
                              ),
                              boxShadow: legal
                                  ? <BoxShadow>[
                                      BoxShadow(
                                        color: color.withValues(alpha: 0.35),
                                        blurRadius: 10,
                                      ),
                                    ]
                                  : const <BoxShadow>[],
                            ),
                            child: Center(
                              child: (isP1 || isP2)
                                  ? Text(
                                      isP1 ? 'P1' : (_vsBot ? 'BOT' : 'P2'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// =============================================================================
// SHARED COMPACT TOOL BUTTON
// =============================================================================

class _CompactToolButton extends StatelessWidget {
  const _CompactToolButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.22) : ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active
                ? color.withValues(alpha: 0.8)
                : ArcadeColors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? color : ArcadeColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
