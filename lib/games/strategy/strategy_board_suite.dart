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

// ============================================================================
// SHARED STRATEGY HELPERS
// ============================================================================

String _strategyPlayerName(
  int index, {
  required bool vsBot,
  required List<String> playerNames,
}) {
  if (vsBot && index > 0) return 'Arcade Bot';
  if (index >= 0 &&
      index < playerNames.length &&
      playerNames[index].trim().isNotEmpty) {
    return playerNames[index].trim();
  }
  return ArcadeColors.playerName(index, isBot: vsBot);
}

class _StrategyBoardContainer extends StatelessWidget {
  const _StrategyBoardContainer({
    required this.child,
    this.accent = ArcadeColors.cyan,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;
  final Color accent;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: ArcadeColors.bgBoard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: accent.withValues(alpha: 0.34),
          width: 1.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.14),
            blurRadius: 24,
            spreadRadius: 1,
          ),
        ],
      ),
      child: child,
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  const _ActionPillButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final activeColor = enabled ? color : ArcadeColors.textMuted;
    return Material(
      color: selected
          ? activeColor.withValues(alpha: 0.24)
          : ArcadeColors.bgElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? activeColor
                  : activeColor.withValues(alpha: enabled ? 0.42 : 0.18),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: activeColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: activeColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 1. NIM HEAPS (GameId.nim)
// ============================================================================

class _NimSnapshot {
  const _NimSnapshot({
    required this.heaps,
    required this.currentPlayer,
    required this.moveCount,
    required this.stonesTaken,
  });

  final List<int> heaps;
  final int currentPlayer;
  final int moveCount;
  final List<int> stonesTaken;
}

class NimMove {
  const NimMove(this.row, this.count);
  final int row;
  final int count;
}

class NimEngine {
  NimEngine({this.vsBot = false})
      : heaps = <int>[1, 3, 5, 7],
        stonesTaken = <int>[0, 0];

  static const List<int> initialHeaps = <int>[1, 3, 5, 7];

  bool vsBot;
  List<int> heaps;
  int currentPlayer = 0;
  int moveCount = 0;
  List<int> stonesTaken;
  bool isFinished = false;
  int? winnerIndex;
  final List<_NimSnapshot> _undoStack = <_NimSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;
  int get totalRemaining => heaps.fold<int>(0, (sum, v) => sum + v);

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    heaps = List<int>.from(initialHeaps);
    currentPlayer = 0;
    moveCount = 0;
    stonesTaken = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
    _undoStack.clear();
  }

  bool take(int row, int count) {
    if (isFinished) return false;
    if (row < 0 || row >= heaps.length) return false;
    if (count < 1 || count > heaps[row]) return false;

    _undoStack.add(
      _NimSnapshot(
        heaps: List<int>.from(heaps),
        currentPlayer: currentPlayer,
        moveCount: moveCount,
        stonesTaken: List<int>.from(stonesTaken),
      ),
    );

    heaps[row] -= count;
    stonesTaken[currentPlayer] += count;
    moveCount++;

    if (totalRemaining == 0) {
      isFinished = true;
      winnerIndex = currentPlayer;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    heaps = snap.heaps;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    stonesTaken = snap.stonesTaken;
    isFinished = false;
    winnerIndex = null;
    return true;
  }

  NimMove? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final nonEmpty = <int>[
      for (int i = 0; i < heaps.length; i++)
        if (heaps[i] > 0) i,
    ];
    if (nonEmpty.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final row = nonEmpty[random.nextInt(nonEmpty.length)];
      final count = 1 + random.nextInt(heaps[row]);
      return NimMove(row, count);
    }

    // Immediate finish if only 1 heap remains
    if (nonEmpty.length == 1) {
      final row = nonEmpty.first;
      if (difficulty == BotDifficulty.superHard || random.nextDouble() < 0.85) {
        return NimMove(row, heaps[row]);
      }
    }

    if (difficulty == BotDifficulty.hard && random.nextDouble() < 0.35) {
      final row = nonEmpty[random.nextInt(nonEmpty.length)];
      final count = 1 + random.nextInt(heaps[row]);
      return NimMove(row, count);
    }

    // Exact XOR Nim-sum optimal play
    int nimSum = 0;
    for (final h in heaps) {
      nimSum ^= h;
    }
    if (nimSum != 0) {
      for (int i = 0; i < heaps.length; i++) {
        final target = heaps[i] ^ nimSum;
        if (target < heaps[i]) {
          return NimMove(i, heaps[i] - target);
        }
      }
    }

    // Losing position (nimSum == 0): take 1 from largest heap to prolong game
    int bestRow = nonEmpty.first;
    for (final r in nonEmpty) {
      if (heaps[r] > heaps[bestRow]) bestRow = r;
    }
    return NimMove(bestRow, 1);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vsBot': vsBot,
        'heaps': heaps,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'stonesTaken': stonesTaken,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static NimEngine fromJson(Map<String, dynamic> json) {
    final engine = NimEngine(vsBot: (json['vsBot'] as bool?) ?? false);
    final rawHeaps = json['heaps'];
    if (rawHeaps is List && rawHeaps.length == 4) {
      engine.heaps = rawHeaps.map((e) => (e as num).toInt()).toList();
    }
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    final rawTaken = json['stonesTaken'];
    if (rawTaken is List && rawTaken.length == 2) {
      engine.stonesTaken = rawTaken.map((e) => (e as num).toInt()).toList();
    }
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return engine;
  }
}

class NimScreen extends StatefulWidget {
  const NimScreen({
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
  State<NimScreen> createState() => _NimScreenState();
}

class _NimScreenState extends State<NimScreen> {
  late NimEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int? _selectedRow;
  final Set<int> _selectedStones = <int>{};
  int? _lastBotRow;
  int? _lastBotCount;

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.nim);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = NimEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames =
          snap.playerNames.isNotEmpty ? snap.playerNames : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.nim);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = NimEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'nim_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _applyTake(move.row, move.count, fromBot: true);
        }
      });
    }
  }

  void _toggleStone(int row, int stoneIndex) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;
    if (stoneIndex >= _engine.heaps[row]) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      if (_selectedRow != row) {
        _selectedRow = row;
        _selectedStones
          ..clear()
          ..add(stoneIndex);
      } else if (_selectedStones.contains(stoneIndex)) {
        _selectedStones.remove(stoneIndex);
        if (_selectedStones.isEmpty) _selectedRow = null;
      } else {
        _selectedStones.add(stoneIndex);
      }
    });
  }

  void _selectEntireRow(int row) {
    if (_engine.isFinished || _engine.heaps[row] == 0) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    setState(() {
      _selectedRow = row;
      _selectedStones
        ..clear()
        ..addAll(List<int>.generate(_engine.heaps[row], (i) => i));
    });
  }

  Future<void> _applyTake(int row, int count, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    if (!_engine.take(row, count)) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);

    setState(() {
      _selectedRow = null;
      _selectedStones.clear();
      _lastBotRow = fromBot ? row : null;
      _lastBotCount = fromBot ? count : null;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.nim,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.stonesTaken),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      await widget.cache.saveGameState(
        CachedGameState(
          gameId: GameId.nim,
          sessionId: _sessionId,
          playerCount: 2,
          vsBot: _engine.vsBot,
          activePlayer: _engine.currentPlayer,
          moveCount: _engine.moveCount,
          scores: List<int>.from(_engine.stonesTaken),
          isFinished: false,
          winnerIndex: null,
          durationSeconds: _elapsedSeconds,
          updatedAtIso: DateTime.now().toIso8601String(),
          payload: _engine.toJson(),
          difficulty: _difficulty,
          playerNames: _playerNames,
        ),
      );
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      // Undo back to human turn if possible
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) {
        _engine.undo();
      }
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {
      _selectedRow = null;
      _selectedStones.clear();
      _lastBotRow = null;
      _lastBotCount = null;
    });
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'nim_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedRow = null;
      _selectedStones.clear();
      _lastBotRow = null;
      _lastBotCount = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.nim);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final selectedCount = _selectedStones.length;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is computing XOR Nim-sum...'
            : selectedCount > 0
                ? 'Selected $selectedCount stone${selectedCount == 1 ? '' : 's'} from Row ${_selectedRow! + 1}'
                : _lastBotRow != null
                    ? 'Bot took $_lastBotCount from Row ${_lastBotRow! + 1} · ${_engine.totalRemaining} left'
                    : 'Tap 1+ stones in any single row, then confirm take';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.stonesTaken,
      vsBot: _engine.vsBot,
      scoreUnit: ' stones',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Draw'
          : '$winnerName claimed the final stone to win!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.clamp(280.0, 540.0);
          final stoneSize = ((maxW - 120) / 7).clamp(24.0, 44.0);

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxW),
              child: _StrategyBoardContainer(
                accent: activeColor,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'STONES REMAINING: ${_engine.totalRemaining}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ArcadeColors.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Last stone wins',
                          style: TextStyle(
                            color: ArcadeColors.amber,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ...List<Widget>.generate(4, (row) {
                      final count = _engine.heaps[row];
                      final original = NimEngine.initialHeaps[row];
                      final isRowSelected = _selectedRow == row;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isRowSelected
                              ? activeColor.withValues(alpha: 0.1)
                              : ArcadeColors.bgSurface.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isRowSelected
                                ? activeColor.withValues(alpha: 0.65)
                                : ArcadeColors.borderSubtle,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            SizedBox(
                              width: 44,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    'R${row + 1}',
                                    style: const TextStyle(
                                      color: ArcadeColors.textMuted,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '$count',
                                    style: TextStyle(
                                      color: count > 0
                                          ? ArcadeColors.textPrimary
                                          : ArcadeColors.textMuted,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.center,
                                  children: List<Widget>.generate(original, (idx) {
                                    final alive = idx < count;
                                    final selected = isRowSelected &&
                                        _selectedStones.contains(idx);
                                    if (!alive) {
                                      return Container(
                                        width: stoneSize,
                                        height: stoneSize,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white
                                              .withValues(alpha: 0.03),
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.06),
                                          ),
                                        ),
                                      );
                                    }

                                    final stoneColor = selected
                                        ? activeColor
                                        : ArcadeColors.amber;
                                    return GestureDetector(
                                      onTap: () => _toggleStone(row, idx),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 160),
                                        width: stoneSize,
                                        height: stoneSize,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: RadialGradient(
                                            center: const Alignment(-0.3, -0.3),
                                            colors: <Color>[
                                              Colors.white
                                                  .withValues(alpha: 0.78),
                                              stoneColor,
                                              stoneColor.withValues(alpha: 0.55),
                                            ],
                                          ),
                                          border: Border.all(
                                            color: selected
                                                ? Colors.white
                                                : stoneColor
                                                    .withValues(alpha: 0.7),
                                            width: selected ? 2.2 : 1.2,
                                          ),
                                          boxShadow: <BoxShadow>[
                                            BoxShadow(
                                              color: stoneColor.withValues(
                                                alpha: selected ? 0.65 : 0.25,
                                              ),
                                              blurRadius: selected ? 14 : 6,
                                            ),
                                          ],
                                        ),
                                        child: selected
                                            ? Icon(
                                                Icons.check_rounded,
                                                size: stoneSize * 0.5,
                                                color: ArcadeColors.bgDeep,
                                              )
                                            : null,
                                      ),
                                    );
                                  }),
                                ),
                              ),
                            ),
                            if (count > 0 && !isBotTurn && !_engine.isFinished)
                              GestureDetector(
                                onTap: () => _selectEntireRow(row),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: ArcadeColors.bgElevated,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: ArcadeColors.borderSubtle,
                                    ),
                                  ),
                                  child: const Text(
                                    'ALL',
                                    style: TextStyle(
                                      color: ArcadeColors.textSecondary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const SizedBox(width: 34),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: ArcadeButton(
                        label: selectedCount > 0
                            ? 'TAKE $selectedCount STONE${selectedCount == 1 ? '' : 'S'}'
                            : 'SELECT STONES TO TAKE',
                        icon: Icons.layers_clear_rounded,
                        color: activeColor,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed:
                            selectedCount > 0 && !isBotTurn && !_engine.isFinished
                                ? () => _applyTake(_selectedRow!, selectedCount)
                                : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 2. BATTLESHIP (GameId.battleship)
// ============================================================================

class _NavalShip {
  _NavalShip({
    required this.name,
    required this.length,
    required this.cells,
  });

  final String name;
  final int length;
  List<math.Point<int>> cells;

  bool isSunk(List<List<int>> enemyShots) {
    if (cells.isEmpty) return false;
    for (final p in cells) {
      if (enemyShots[p.x][p.y] != 2) return false;
    }
    return true;
  }
}

class _ShotResult {
  const _ShotResult({
    required this.hit,
    required this.sunkName,
    required this.alreadyShot,
  });

  final bool hit;
  final String? sunkName;
  final bool alreadyShot;
}

class BattleshipEngine {
  BattleshipEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int gridSize = 8;
  static const List<int> shipLengths = <int>[4, 3, 3, 2];
  static const List<String> shipNames = <String>[
    'Dreadnought',
    'Cruiser',
    'Submarine',
    'Destroyer',
  ];
  static const int totalShipCells = 12;

  bool vsBot;
  bool isSetupPhase = true;
  int setupPlayer = 0;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  late List<List<_NavalShip>> fleets;
  late List<List<List<int>>> shots; // shots[attacker][r][c]: 0=none,1=miss,2=hit
  late List<int> hitsLanded;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    isSetupPhase = true;
    setupPlayer = 0;
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    hitsLanded = <int>[0, 0];
    shots = List<List<List<int>>>.generate(
      2,
      (_) => List<List<int>>.generate(
        gridSize,
        (_) => List<int>.filled(gridSize, 0),
      ),
    );
    fleets = List<List<_NavalShip>>.generate(
      2,
      (_) => List<_NavalShip>.generate(
        shipLengths.length,
        (i) => _NavalShip(
          name: shipNames[i],
          length: shipLengths[i],
          cells: <math.Point<int>>[],
        ),
      ),
    );
    randomizeFleet(0);
    randomizeFleet(1);
  }

  void randomizeFleet(int player, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final fleet = fleets[player];
    for (final s in fleet) {
      s.cells = <math.Point<int>>[];
    }
    final occupied = <math.Point<int>>{};

    for (final ship in fleet) {
      bool placed = false;
      for (int attempt = 0; attempt < 400 && !placed; attempt++) {
        final horiz = random.nextBool();
        final r = random.nextInt(horiz ? gridSize : gridSize - ship.length + 1);
        final c = random.nextInt(horiz ? gridSize - ship.length + 1 : gridSize);
        final candidates = <math.Point<int>>[
          for (int k = 0; k < ship.length; k++)
            math.Point<int>(horiz ? r : r + k, horiz ? c + k : c),
        ];
        if (candidates.every((p) => !occupied.contains(p))) {
          ship.cells = candidates;
          occupied.addAll(candidates);
          placed = true;
        }
      }
      if (!placed) {
        // Fallback deterministic placement
        for (int r = 0; r < gridSize && !placed; r++) {
          for (int c = 0; c <= gridSize - ship.length && !placed; c++) {
            final candidates = <math.Point<int>>[
              for (int k = 0; k < ship.length; k++) math.Point<int>(r, c + k),
            ];
            if (candidates.every((p) => !occupied.contains(p))) {
              ship.cells = candidates;
              occupied.addAll(candidates);
              placed = true;
            }
          }
        }
      }
    }
  }

  bool moveShip(
    int player,
    int shipIndex,
    int r,
    int c, {
    required bool horizontal,
  }) {
    if (shipIndex < 0 || shipIndex >= fleets[player].length) return false;
    final ship = fleets[player][shipIndex];
    final dr = horizontal ? 0 : 1;
    final dc = horizontal ? 1 : 0;
    final endR = r + dr * (ship.length - 1);
    final endC = c + dc * (ship.length - 1);
    if (r < 0 || c < 0 || endR >= gridSize || endC >= gridSize) return false;

    final occupiedByOthers = <math.Point<int>>{};
    for (int i = 0; i < fleets[player].length; i++) {
      if (i == shipIndex) continue;
      occupiedByOthers.addAll(fleets[player][i].cells);
    }

    final nextCells = <math.Point<int>>[
      for (int k = 0; k < ship.length; k++)
        math.Point<int>(r + dr * k, c + dc * k),
    ];
    if (nextCells.any(occupiedByOthers.contains)) return false;
    ship.cells = nextCells;
    return true;
  }

  int? shipIndexAt(int player, int r, int c) {
    final target = math.Point<int>(r, c);
    for (int i = 0; i < fleets[player].length; i++) {
      if (fleets[player][i].cells.contains(target)) return i;
    }
    return null;
  }

  bool isShipHorizontal(int player, int shipIndex) {
    final cells = fleets[player][shipIndex].cells;
    if (cells.length < 2) return true;
    return cells[0].x == cells[1].x;
  }

  _ShotResult fireShot(int attacker, int r, int c) {
    if (isFinished || isSetupPhase) {
      return const _ShotResult(hit: false, sunkName: null, alreadyShot: true);
    }
    if (shots[attacker][r][c] != 0) {
      return const _ShotResult(hit: false, sunkName: null, alreadyShot: true);
    }

    final defender = 1 - attacker;
    final target = math.Point<int>(r, c);
    _NavalShip? hitShip;
    for (final ship in fleets[defender]) {
      if (ship.cells.contains(target)) {
        hitShip = ship;
        break;
      }
    }

    moveCount++;
    if (hitShip == null) {
      shots[attacker][r][c] = 1;
      return const _ShotResult(hit: false, sunkName: null, alreadyShot: false);
    }

    shots[attacker][r][c] = 2;
    hitsLanded[attacker]++;
    final sunk = hitShip.isSunk(shots[attacker]);
    if (hitsLanded[attacker] >= totalShipCells) {
      isFinished = true;
      winnerIndex = attacker;
    }
    return _ShotResult(
      hit: true,
      sunkName: sunk ? hitShip.name : null,
      alreadyShot: false,
    );
  }

  math.Point<int>? chooseBotShot(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final botShots = shots[1];
    final unshot = <math.Point<int>>[
      for (int r = 0; r < gridSize; r++)
        for (int c = 0; c < gridSize; c++)
          if (botShots[r][c] == 0) math.Point<int>(r, c),
    ];
    if (unshot.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      return unshot[random.nextInt(unshot.length)];
    }

    final sunkCells = <math.Point<int>>{};
    final remainingLengths = <int>[];
    for (final ship in fleets[0]) {
      if (ship.isSunk(botShots)) {
        sunkCells.addAll(ship.cells);
      } else {
        remainingLengths.add(ship.length);
      }
    }

    final activeHits = <math.Point<int>>[
      for (int r = 0; r < gridSize; r++)
        for (int c = 0; c < gridSize; c++)
          if (botShots[r][c] == 2 && !sunkCells.contains(math.Point<int>(r, c)))
            math.Point<int>(r, c),
    ];

    if (difficulty == BotDifficulty.hard) {
      if (activeHits.isNotEmpty) {
        // Prefer aligned extension if two active hits share row or column
        final alignedTargets = <math.Point<int>>[];
        for (final h in activeHits) {
          final hasRowNeighbor =
              activeHits.any((o) => o != h && o.x == h.x && (o.y - h.y).abs() == 1);
          final hasColNeighbor =
              activeHits.any((o) => o != h && o.y == h.y && (o.x - h.x).abs() == 1);
          if (hasRowNeighbor) {
            for (final dc in const <int>[-1, 1]) {
              final nr = h.x;
              final nc = h.y + dc;
              if (nr >= 0 &&
                  nr < gridSize &&
                  nc >= 0 &&
                  nc < gridSize &&
                  botShots[nr][nc] == 0) {
                alignedTargets.add(math.Point<int>(nr, nc));
              }
            }
          }
          if (hasColNeighbor) {
            for (final dr in const <int>[-1, 1]) {
              final nr = h.x + dr;
              final nc = h.y;
              if (nr >= 0 &&
                  nr < gridSize &&
                  nc >= 0 &&
                  nc < gridSize &&
                  botShots[nr][nc] == 0) {
                alignedTargets.add(math.Point<int>(nr, nc));
              }
            }
          }
        }
        if (alignedTargets.isNotEmpty) {
          return alignedTargets[random.nextInt(alignedTargets.length)];
        }

        final adj = <math.Point<int>>[];
        for (final h in activeHits) {
          for (final d in const <List<int>>[
            <int>[-1, 0],
            <int>[1, 0],
            <int>[0, -1],
            <int>[0, 1],
          ]) {
            final nr = h.x + d[0];
            final nc = h.y + d[1];
            if (nr >= 0 &&
                nr < gridSize &&
                nc >= 0 &&
                nc < gridSize &&
                botShots[nr][nc] == 0) {
              adj.add(math.Point<int>(nr, nc));
            }
          }
        }
        if (adj.isNotEmpty) {
          return adj[random.nextInt(adj.length)];
        }
      }

      // Hunt mode with subtle checkerboard preference
      final parity =
          unshot.where((p) => (p.x + p.y) % 2 == 0).toList();
      if (parity.isNotEmpty) {
        return parity[random.nextInt(parity.length)];
      }
      return unshot[random.nextInt(unshot.length)];
    }

    // Super Hard: Ship-length probability density + parity heatmap
    final heat = List<List<int>>.generate(
      gridSize,
      (_) => List<int>.filled(gridSize, 0),
    );
    final minLen = remainingLengths.isEmpty
        ? 2
        : remainingLengths.reduce(math.min);
    final activeSet = activeHits.toSet();

    for (final len in remainingLengths) {
      for (final horiz in const <bool>[true, false]) {
        final maxR = horiz ? gridSize : gridSize - len + 1;
        final maxC = horiz ? gridSize - len + 1 : gridSize;
        for (int r = 0; r < maxR; r++) {
          for (int c = 0; c < maxC; c++) {
            bool valid = true;
            int coveredHits = 0;
            final cells = <math.Point<int>>[];
            for (int k = 0; k < len; k++) {
              final nr = horiz ? r : r + k;
              final nc = horiz ? c + k : c;
              final p = math.Point<int>(nr, nc);
              if (botShots[nr][nc] == 1 || sunkCells.contains(p)) {
                valid = false;
                break;
              }
              if (activeSet.contains(p)) coveredHits++;
              cells.add(p);
            }
            if (!valid) continue;

            if (activeSet.isNotEmpty) {
              if (coveredHits == 0) continue;
              final weight = 120 * coveredHits * coveredHits;
              for (final p in cells) {
                if (botShots[p.x][p.y] == 0) {
                  heat[p.x][p.y] += weight;
                }
              }
            } else {
              for (final p in cells) {
                if (botShots[p.x][p.y] == 0) {
                  final parityBonus = ((p.x + p.y) % minLen == 0) ? 2 : 1;
                  heat[p.x][p.y] += parityBonus;
                }
              }
            }
          }
        }
      }
    }

    // Fallback if active hits had weird cross configuration with no single ship fit
    int bestHeat = -1;
    final bestCells = <math.Point<int>>[];
    for (final p in unshot) {
      final h = heat[p.x][p.y];
      if (h > bestHeat) {
        bestHeat = h;
        bestCells
          ..clear()
          ..add(p);
      } else if (h == bestHeat) {
        bestCells.add(p);
      }
    }
    if (bestHeat <= 0 && activeHits.isNotEmpty) {
      for (final h in activeHits) {
        for (final d in const <List<int>>[
          <int>[-1, 0],
          <int>[1, 0],
          <int>[0, -1],
          <int>[0, 1],
        ]) {
          final nr = h.x + d[0];
          final nc = h.y + d[1];
          if (nr >= 0 &&
              nr < gridSize &&
              nc >= 0 &&
              nc < gridSize &&
              botShots[nr][nc] == 0) {
            return math.Point<int>(nr, nc);
          }
        }
      }
    }
    return bestCells[random.nextInt(bestCells.length)];
  }
}

class BattleshipScreen extends StatefulWidget {
  const BattleshipScreen({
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
  State<BattleshipScreen> createState() => _BattleshipScreenState();
}

class _BattleshipScreenState extends State<BattleshipScreen> {
  late BattleshipEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _selectedShipIdx = 0;
  bool _placeHorizontal = true;
  bool _showPrivacyCurtain = false;
  bool _awaitingPassTurn = false;
  String? _turnFeedback;
  String _curtainPrompt = '';

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.battleship);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty =
        cfg?.difficulty ?? snap?.difficulty ?? widget.cache.difficultyFor(GameId.battleship);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = BattleshipEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'bat_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _selectedShipIdx = 0;
    _placeHorizontal = true;
    _showPrivacyCurtain = false;
    _awaitingPassTurn = false;
    _turnFeedback = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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
    super.dispose();
  }

  void _onTapSetupCell(int r, int c) {
    if (!_engine.isSetupPhase) return;
    final p = _engine.setupPlayer;
    final existingIdx = _engine.shipIndexAt(p, r, c);
    if (existingIdx != null && existingIdx != _selectedShipIdx) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      setState(() {
        _selectedShipIdx = existingIdx;
        _placeHorizontal = _engine.isShipHorizontal(p, existingIdx);
      });
      return;
    }

    if (_engine.moveShip(
      p,
      _selectedShipIdx,
      r,
      c,
      horizontal: _placeHorizontal,
    )) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {});
    } else {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }
  }

  void _confirmFleetPlacement() {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    if (_engine.vsBot) {
      _engine.randomizeFleet(1);
      setState(() {
        _engine.isSetupPhase = false;
        _engine.currentPlayer = 0;
        _turnFeedback = 'Fleet deployed! Tap enemy radar to fire.';
      });
      return;
    }

    if (_engine.setupPlayer == 0) {
      setState(() {
        _engine.setupPlayer = 1;
        _selectedShipIdx = 0;
        _placeHorizontal = true;
        _showPrivacyCurtain = true;
        _curtainPrompt = 'Deploy your 4 warships secretly on the 8×8 grid.';
      });
    } else {
      setState(() {
        _engine.isSetupPhase = false;
        _engine.currentPlayer = 0;
        _showPrivacyCurtain = true;
        _curtainPrompt = 'All fleets deployed! Take command and fire the opening salvo.';
      });
    }
  }

  Future<void> _fireAt(int r, int c, {bool fromBot = false}) async {
    if (_engine.isSetupPhase || _engine.isFinished) return;
    if (_awaitingPassTurn || _showPrivacyCurtain) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final attacker = _engine.currentPlayer;
    final outcome = _engine.fireShot(attacker, r, c);
    if (outcome.alreadyShot) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      outcome.hit ? ArcadeSfx.capture : ArcadeSfx.tap,
    );

    final coord = '${String.fromCharCode(65 + c)}${r + 1}';
    final msg = outcome.sunkName != null
        ? 'DIRECT HIT at $coord · ${outcome.sunkName!.toUpperCase()} SUNK!'
        : outcome.hit
            ? 'DIRECT HIT at $coord!'
            : 'Splash — Miss at $coord';

    if (_engine.isFinished) {
      setState(() {
        _turnFeedback = msg;
        _showVictoryOverlay = true;
      });
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.battleship,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.hitsLanded),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
      return;
    }

    if (_engine.vsBot) {
      setState(() {
        _turnFeedback = fromBot ? 'Bot fired: $msg' : msg;
        _engine.currentPlayer = 1 - attacker;
      });
      if (_engine.currentPlayer == 1) {
        _botTimer?.cancel();
        _botTimer = Timer(const Duration(milliseconds: 580), () {
          if (!mounted || _engine.isFinished) return;
          final shot = _engine.chooseBotShot(_difficulty);
          if (shot != null) {
            _fireAt(shot.x, shot.y, fromBot: true);
          }
        });
      }
    } else {
      // Pass & Play: let shooter see result, then tap to hand over device
      setState(() {
        _turnFeedback = msg;
        _awaitingPassTurn = true;
      });
    }
  }

  void _passToNextPlayer() {
    if (!_awaitingPassTurn) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    setState(() {
      _awaitingPassTurn = false;
      _engine.currentPlayer = 1 - _engine.currentPlayer;
      _showPrivacyCurtain = true;
      _curtainPrompt = 'Hide your fleet! Tap to reveal your radar and warships.';
    });
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'bat_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedShipIdx = 0;
      _placeHorizontal = true;
      _showPrivacyCurtain = false;
      _awaitingPassTurn = false;
      _turnFeedback = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.battleship);
    final activeIdx =
        _engine.isSetupPhase ? _engine.setupPlayer : _engine.currentPlayer;
    final activeColor = ArcadeColors.playerColor(activeIdx);
    final activeName = _strategyPlayerName(
      activeIdx,
      vsBot: _engine.vsBot,
      playerNames: _playerNames,
    );
    final isBotTurn = !_engine.isSetupPhase &&
        _engine.vsBot &&
        !_engine.isFinished &&
        _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : _engine.isSetupPhase
            ? '$activeName: Arrange fleet (4, 3, 3, 2) then Deploy'
            : isBotTurn
                ? 'Bot (${_difficulty.label}) is scanning radar...'
                : _turnFeedback ?? 'Tap enemy radar cell to launch strike';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: activeIdx,
      playerCount: 2,
      scores: _engine.hitsLanded,
      vsBot: _engine.vsBot,
      scoreUnit: '/12',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: '$winnerName sank all 4 enemy warships!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          if (_showPrivacyCurtain && !_engine.isFinished) {
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: PassDeviceCurtain(
                playerName: activeName,
                playerColor: activeColor,
                prompt: _curtainPrompt,
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _showPrivacyCurtain = false),
              ),
            );
          }

          if (_engine.isSetupPhase) {
            return _buildSetupView(constraints, activeIdx, activeColor);
          }
          return _buildBattleView(constraints, activeColor, isBotTurn);
        },
      ),
    );
  }

  Widget _buildSetupView(
    BoxConstraints constraints,
    int player,
    Color activeColor,
  ) {
    final maxW = constraints.maxWidth.clamp(280.0, 440.0);
    final gridPx = math.min(maxW - 28, (constraints.maxHeight - 170).clamp(180.0, 340.0));
    final fleet = _engine.fleets[player];

    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: _StrategyBoardContainer(
          accent: activeColor,
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: List<Widget>.generate(fleet.length, (i) {
                  final ship = fleet[i];
                  final selected = i == _selectedShipIdx;
                  return GestureDetector(
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() {
                        _selectedShipIdx = i;
                        _placeHorizontal = _engine.isShipHorizontal(player, i);
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? activeColor.withValues(alpha: 0.22)
                            : ArcadeColors.bgElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? activeColor
                              : ArcadeColors.borderSubtle,
                        ),
                      ),
                      child: Text(
                        '${ship.name} (${ship.length})',
                        style: TextStyle(
                          color: selected
                              ? activeColor
                              : ArcadeColors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: gridPx,
                height: gridPx,
                child: _buildSeaGrid(
                  viewerFleetPlayer: player,
                  shotsOverlay: null,
                  showShips: true,
                  highlightShipIdx: _selectedShipIdx,
                  accent: activeColor,
                  onTapCell: _onTapSetupCell,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  _ActionPillButton(
                    label: _placeHorizontal ? 'ORIENT: HORIZ' : 'ORIENT: VERT',
                    icon: Icons.rotate_90_degrees_cw_rounded,
                    color: ArcadeColors.amber,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _placeHorizontal = !_placeHorizontal);
                      final cells = fleet[_selectedShipIdx].cells;
                      if (cells.isNotEmpty) {
                        _engine.moveShip(
                          player,
                          _selectedShipIdx,
                          cells.first.x,
                          cells.first.y,
                          horizontal: _placeHorizontal,
                        );
                      }
                    },
                  ),
                  _ActionPillButton(
                    label: 'RANDOMIZE',
                    icon: Icons.shuffle_rounded,
                    color: ArcadeColors.violet,
                    onTap: () {
                      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                      setState(() => _engine.randomizeFleet(player));
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ArcadeButton(
                  label: 'DEPLOY FLEET',
                  icon: Icons.check_circle_rounded,
                  color: activeColor,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: _confirmFleetPlacement,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBattleView(
    BoxConstraints constraints,
    Color activeColor,
    bool isBotTurn,
  ) {
    final viewer = _engine.vsBot ? 0 : _engine.currentPlayer;
    final defender = 1 - viewer;
    final wide = constraints.maxWidth >= 560;
    final radarShots = _engine.shots[viewer];
    final enemyShotsOnViewer = _engine.shots[defender];

    if (wide) {
      final gridSize = math.min(
        (constraints.maxWidth - 80) / 2,
        (constraints.maxHeight - 105).clamp(180.0, 360.0),
      );
      return SingleChildScrollView(
        child: _StrategyBoardContainer(
          accent: activeColor,
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Column(
                    children: <Widget>[
                      Text(
                        'RADAR ATTACK GRID',
                        style: TextStyle(
                          color: activeColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: gridSize,
                        height: gridSize,
                        child: _buildSeaGrid(
                          viewerFleetPlayer: defender,
                          shotsOverlay: radarShots,
                          showShips: _engine.isFinished,
                          accent: activeColor,
                          onTapCell: isBotTurn || _awaitingPassTurn
                              ? null
                              : (r, c) => _fireAt(r, c),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Column(
                    children: <Widget>[
                      const Text(
                        'YOUR FLEET',
                        style: TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: gridSize,
                        height: gridSize,
                        child: _buildSeaGrid(
                          viewerFleetPlayer: viewer,
                          shotsOverlay: enemyShotsOnViewer,
                          showShips: true,
                          accent: ArcadeColors.playerColor(viewer),
                          onTapCell: null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildFleetStatusRow(defender, enemyShots: radarShots),
              if (_awaitingPassTurn) ...<Widget>[
                const SizedBox(height: 10),
                ArcadeButton(
                  label: 'END TURN · PASS DEVICE',
                  icon: Icons.swap_horiz_rounded,
                  color: ArcadeColors.amber,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: _passToNextPlayer,
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Narrow portrait layout: full-width Radar + compact Your Fleet mini-grid below
    final maxW = constraints.maxWidth.clamp(280.0, 440.0);
    final radarPx = math.min(maxW - 28, (constraints.maxHeight * 0.50).clamp(180.0, 300.0));
    final miniPx = (radarPx * 0.56).clamp(120.0, 180.0);

    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: _StrategyBoardContainer(
          accent: activeColor,
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'RADAR ATTACK GRID',
                    style: TextStyle(
                      color: activeColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                    ),
                  ),
                  Text(
                    'Hits: ${_engine.hitsLanded[viewer]}/12',
                    style: const TextStyle(
                      color: ArcadeColors.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: radarPx,
                height: radarPx,
                child: _buildSeaGrid(
                  viewerFleetPlayer: defender,
                  shotsOverlay: radarShots,
                  showShips: _engine.isFinished,
                  accent: activeColor,
                  onTapCell: isBotTurn || _awaitingPassTurn
                      ? null
                      : (r, c) => _fireAt(r, c),
                ),
              ),
              if (_awaitingPassTurn) ...<Widget>[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ArcadeButton(
                    label: 'END TURN · PASS DEVICE',
                    icon: Icons.swap_horiz_rounded,
                    color: ArcadeColors.amber,
                    compact: true,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: _passToNextPlayer,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: miniPx,
                    height: miniPx,
                    child: _buildSeaGrid(
                      viewerFleetPlayer: viewer,
                      shotsOverlay: enemyShotsOnViewer,
                      showShips: true,
                      accent: ArcadeColors.playerColor(viewer),
                      onTapCell: null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'ENEMY FLEET STATUS',
                          style: TextStyle(
                            color: ArcadeColors.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._engine.fleets[defender].map((ship) {
                          final sunk = ship.isSunk(radarShots);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  sunk
                                      ? Icons.dangerous_rounded
                                      : Icons.directions_boat_rounded,
                                  size: 14,
                                  color: sunk
                                      ? ArcadeColors.coral
                                      : ArcadeColors.emerald,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${ship.name} (${ship.length})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: sunk
                                          ? ArcadeColors.textMuted
                                          : ArcadeColors.textPrimary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      decoration: sunk
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFleetStatusRow(
    int defender, {
    required List<List<int>> enemyShots,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: _engine.fleets[defender].map((ship) {
        final sunk = ship.isSunk(enemyShots);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: sunk
                ? ArcadeColors.coral.withValues(alpha: 0.16)
                : ArcadeColors.bgElevated,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: sunk ? ArcadeColors.coral : ArcadeColors.borderSubtle,
            ),
          ),
          child: Text(
            '${ship.name} (${ship.length})${sunk ? ' SUNK' : ''}',
            style: TextStyle(
              color: sunk ? ArcadeColors.coral : ArcadeColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSeaGrid({
    required int viewerFleetPlayer,
    required List<List<int>>? shotsOverlay,
    required bool showShips,
    required Color accent,
    int? highlightShipIdx,
    void Function(int r, int c)? onTapCell,
  }) {
    const n = BattleshipEngine.gridSize;
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: n,
        mainAxisSpacing: 2.5,
        crossAxisSpacing: 2.5,
      ),
      itemCount: n * n,
      itemBuilder: (context, idx) {
        final r = idx ~/ n;
        final c = idx % n;
        final shipIdx =
            showShips ? _engine.shipIndexAt(viewerFleetPlayer, r, c) : null;
        final shot = shotsOverlay != null ? shotsOverlay[r][c] : 0;
        final isSelectedShip =
            highlightShipIdx != null && shipIdx == highlightShipIdx;

        Color bg = ArcadeColors.bgSurface;
        if (shot == 2) {
          bg = ArcadeColors.coral.withValues(alpha: 0.32);
        } else if (shot == 1) {
          bg = ArcadeColors.bgElevated.withValues(alpha: 0.7);
        } else if (shipIdx != null) {
          bg = isSelectedShip
              ? ArcadeColors.amber.withValues(alpha: 0.38)
              : accent.withValues(alpha: 0.28);
        }

        return GestureDetector(
          onTap: onTapCell != null ? () => onTapCell(r, c) : null,
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: shot == 2
                    ? ArcadeColors.coral
                    : isSelectedShip
                        ? ArcadeColors.amber
                        : shipIdx != null
                            ? accent.withValues(alpha: 0.75)
                            : ArcadeColors.borderSubtle,
                width: shot == 2 || isSelectedShip ? 1.4 : 0.8,
              ),
            ),
            child: Center(
              child: shot == 2
                  ? const Icon(
                      Icons.local_fire_department_rounded,
                      size: 14,
                      color: ArcadeColors.coral,
                    )
                  : shot == 1
                      ? Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: ArcadeColors.textMuted,
                          ),
                        )
                      : shipIdx != null
                          ? Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2),
                                color: isSelectedShip
                                    ? ArcadeColors.amber
                                    : accent,
                              ),
                            )
                          : null,
            ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// 3. HEX BRIDGE (GameId.hex)
// ============================================================================

class _HexSnapshot {
  const _HexSnapshot({
    required this.board,
    required this.currentPlayer,
    required this.moveCount,
    required this.placedCounts,
  });

  final List<List<int>> board;
  final int currentPlayer;
  final int moveCount;
  final List<int> placedCounts;
}

class HexEngine {
  HexEngine({this.vsBot = false})
      : board = List<List<int>>.generate(
          size,
          (_) => List<int>.filled(size, -1),
        ),
        placedCounts = <int>[0, 0];

  static const int size = 7;
  static const List<List<int>> _dirs = <List<int>>[
    <int>[-1, 0],
    <int>[-1, 1],
    <int>[0, -1],
    <int>[0, 1],
    <int>[1, -1],
    <int>[1, 0],
  ];

  bool vsBot;
  List<List<int>> board;
  int currentPlayer = 0; // 0 = Cyan (Top-Bottom), 1 = Coral (Left-Right)
  int moveCount = 0;
  List<int> placedCounts;
  bool isFinished = false;
  int? winnerIndex;
  List<math.Point<int>> winPath = <math.Point<int>>[];
  math.Point<int>? lastMove;
  final List<_HexSnapshot> _undoStack = <_HexSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, -1),
    );
    currentPlayer = 0;
    moveCount = 0;
    placedCounts = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
    winPath = <math.Point<int>>[];
    lastMove = null;
    _undoStack.clear();
  }

  bool play(int r, int c) {
    if (isFinished) return false;
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    if (board[r][c] != -1) return false;

    _undoStack.add(
      _HexSnapshot(
        board: <List<int>>[for (final row in board) List<int>.from(row)],
        currentPlayer: currentPlayer,
        moveCount: moveCount,
        placedCounts: List<int>.from(placedCounts),
      ),
    );

    board[r][c] = currentPlayer;
    placedCounts[currentPlayer]++;
    moveCount++;
    lastMove = math.Point<int>(r, c);

    final path = _findWinningPath(currentPlayer);
    if (path != null) {
      isFinished = true;
      winnerIndex = currentPlayer;
      winPath = path;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    board = snap.board;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    placedCounts = snap.placedCounts;
    isFinished = false;
    winnerIndex = null;
    winPath = <math.Point<int>>[];
    lastMove = null;
    return true;
  }

  List<math.Point<int>>? _findWinningPath(int player) {
    final queue = Queue<math.Point<int>>();
    final parent = <math.Point<int>, math.Point<int>?>{};

    if (player == 0) {
      for (int c = 0; c < size; c++) {
        if (board[0][c] == 0) {
          final p = math.Point<int>(0, c);
          queue.add(p);
          parent[p] = null;
        }
      }
    } else {
      for (int r = 0; r < size; r++) {
        if (board[r][0] == 1) {
          final p = math.Point<int>(r, 0);
          queue.add(p);
          parent[p] = null;
        }
      }
    }

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      final isGoal = player == 0 ? cur.x == size - 1 : cur.y == size - 1;
      if (isGoal) {
        final path = <math.Point<int>>[];
        math.Point<int>? node = cur;
        while (node != null) {
          path.add(node);
          node = parent[node];
        }
        return path;
      }

      for (final d in _dirs) {
        final nr = cur.x + d[0];
        final nc = cur.y + d[1];
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        if (board[nr][nc] != player) continue;
        final next = math.Point<int>(nr, nc);
        if (!parent.containsKey(next)) {
          parent[next] = cur;
          queue.add(next);
        }
      }
    }
    return null;
  }

  /// 0-1 BFS shortest path cost (# of empty cells needed) to connect borders.
  int _shortestConnectionCost(int player) {
    const inf = 9999;
    final dist = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, inf),
    );
    final deque = DoubleLinkedQueue<math.Point<int>>();

    for (int i = 0; i < size; i++) {
      final r = player == 0 ? 0 : i;
      final c = player == 0 ? i : 0;
      final cell = board[r][c];
      if (cell == 1 - player) continue;
      final cost = cell == player ? 0 : 1;
      dist[r][c] = cost;
      final p = math.Point<int>(r, c);
      if (cost == 0) {
        deque.addFirst(p);
      } else {
        deque.addLast(p);
      }
    }

    while (deque.isNotEmpty) {
      final cur = deque.removeFirst();
      final curDist = dist[cur.x][cur.y];
      if ((player == 0 && cur.x == size - 1) ||
          (player == 1 && cur.y == size - 1)) {
        return curDist;
      }
      for (final d in _dirs) {
        final nr = cur.x + d[0];
        final nc = cur.y + d[1];
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        final cell = board[nr][nc];
        if (cell == 1 - player) continue;
        final nextCost = curDist + (cell == player ? 0 : 1);
        if (nextCost < dist[nr][nc]) {
          dist[nr][nc] = nextCost;
          final next = math.Point<int>(nr, nc);
          if (cell == player) {
            deque.addFirst(next);
          } else {
            deque.addLast(next);
          }
        }
      }
    }
    return inf;
  }

  math.Point<int>? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final empties = <math.Point<int>>[
      for (int r = 0; r < size; r++)
        for (int c = 0; c < size; c++)
          if (board[r][c] == -1) math.Point<int>(r, c),
    ];
    if (empties.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      if (random.nextDouble() < 0.35) {
        for (final p in empties) {
          board[p.x][p.y] = 1;
          final wins = _findWinningPath(1) != null;
          board[p.x][p.y] = -1;
          if (wins) return p;
        }
      }
      return empties[random.nextInt(empties.length)];
    }

    // Immediate win check
    for (final p in empties) {
      board[p.x][p.y] = 1;
      final wins = _findWinningPath(1) != null;
      board[p.x][p.y] = -1;
      if (wins) return p;
    }

    // Immediate block if human is 1 move from winning
    for (final p in empties) {
      board[p.x][p.y] = 0;
      final humanWins = _findWinningPath(0) != null;
      board[p.x][p.y] = -1;
      if (humanWins) return p;
    }

    // Opening center preference
    if (moveCount <= 1 && board[3][3] == -1) {
      return const math.Point<int>(3, 3);
    }

    double bestScore = -1e9;
    math.Point<int> bestMove = empties.first;

    final candidates = difficulty == BotDifficulty.hard
        ? (empties.toList()..shuffle(random)).take(24).toList()
        : empties;

    for (final p in candidates) {
      board[p.x][p.y] = 1;
      final botCost = _shortestConnectionCost(1);
      final humanCost = _shortestConnectionCost(0);
      board[p.x][p.y] = -1;

      final centerDist = (p.x - 3).abs() + (p.y - 3).abs();
      double neighborScore = 0;
      for (final d in _dirs) {
        final nr = p.x + d[0];
        final nc = p.y + d[1];
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          if (board[nr][nc] == 1) neighborScore += 0.6;
          if (board[nr][nc] == 0) neighborScore += 0.35;
        }
      }

      // Bridge pattern bonus on Super Hard
      double bridgeBonus = 0;
      if (difficulty == BotDifficulty.superHard) {
        const bridgeOffsets = <List<int>>[
          <int>[-1, 2],
          <int>[1, 1],
          <int>[2, -1],
          <int>[1, -2],
          <int>[-1, -1],
          <int>[-2, 1],
        ];
        for (final off in bridgeOffsets) {
          final nr = p.x + off[0];
          final nc = p.y + off[1];
          if (nr >= 0 && nr < size && nc >= 0 && nc < size && board[nr][nc] == 1) {
            bridgeBonus += 0.55;
          }
        }
      }

      final score = (humanCost * 1.25 - botCost * 1.35) * 10.0 +
          neighborScore +
          bridgeBonus -
          centerDist * 0.25 +
          (difficulty == BotDifficulty.hard ? random.nextDouble() * 1.2 : random.nextDouble() * 0.05);

      if (score > bestScore) {
        bestScore = score;
        bestMove = p;
      }
    }
    return bestMove;
  }
}

class HexScreen extends StatefulWidget {
  const HexScreen({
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
  State<HexScreen> createState() => _HexScreenState();
}

class _HexScreenState extends State<HexScreen> {
  late HexEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty =
        cfg?.difficulty ?? snap?.difficulty ?? widget.cache.difficultyFor(GameId.hex);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = HexEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'hex_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.hex);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _playHex(move.x, move.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _playHex(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.play(r, c)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

    setState(() {
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.hex,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.placedCounts),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) _engine.undo();
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {});
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'hex_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  ({double radius, double originX, double originY}) _hexGeometry(Size size) {
    const n = HexEngine.size;
    final sqrt3 = math.sqrt(3);
    // Total width in units of radius: sqrt3 * (n + (n - 1) * 0.5) = sqrt3 * 10
    // Total height in units of radius: 2 + (n - 1) * 1.5 = 11
    final pad = 20.0;
    final availW = math.max(60.0, size.width - pad * 2);
    final availH = math.max(60.0, size.height - pad * 2);
    final rFromW = availW / (sqrt3 * (n + (n - 1) * 0.5));
    final rFromH = availH / (2.0 + (n - 1) * 1.5);
    final radius = math.min(rFromW, rFromH);

    final gridW = sqrt3 * radius * (n + (n - 1) * 0.5);
    final gridH = radius * (2.0 + (n - 1) * 1.5);
    final originX = (size.width - gridW) / 2 + sqrt3 * radius * 0.5;
    final originY = (size.height - gridH) / 2 + radius;
    return (radius: radius, originX: originX, originY: originY);
  }

  Offset _hexCenter(int r, int c, double radius, double ox, double oy) {
    final w = math.sqrt(3) * radius;
    final cx = ox + c * w + r * (w * 0.5);
    final cy = oy + r * (radius * 1.5);
    return Offset(cx, cy);
  }

  void _handleBoardTap(Offset localPos, Size boardSize) {
    final geo = _hexGeometry(boardSize);
    int? bestR;
    int? bestC;
    double bestDist = double.infinity;

    for (int r = 0; r < HexEngine.size; r++) {
      for (int c = 0; c < HexEngine.size; c++) {
        final center =
            _hexCenter(r, c, geo.radius, geo.originX, geo.originY);
        final d = (localPos - center).distance;
        if (d < bestDist) {
          bestDist = d;
          bestR = r;
          bestC = c;
        }
      }
    }
    if (bestR != null && bestC != null && bestDist <= geo.radius * 0.95) {
      _playHex(bestR, bestC);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.hex);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is tracing bridge paths...'
            : _engine.currentPlayer == 0
                ? 'Cyan: Connect TOP edge to BOTTOM edge'
                : 'Coral: Connect LEFT edge to RIGHT edge';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.placedCounts,
      vsBot: _engine.vsBot,
      scoreUnit: ' hex',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '$winnerName completed an unbroken ${_engine.winnerIndex == 0 ? 'Top-Bottom' : 'Left-Right'} bridge!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.clamp(260.0, 560.0);
          final maxH = (constraints.maxHeight - 36).clamp(200.0, 400.0);
          final boardSize = Size(maxW, maxH);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.swap_vert_rounded,
                          size: 14, color: ArcadeColors.cyan),
                      SizedBox(width: 4),
                      Text(
                        'Cyan: Top ↔ Bottom',
                        style: TextStyle(
                          color: ArcadeColors.cyan,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.swap_horiz_rounded,
                          size: 14, color: ArcadeColors.coral),
                      SizedBox(width: 4),
                      Text(
                        'Coral: Left ↔ Right',
                        style: TextStyle(
                          color: ArcadeColors.coral,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _StrategyBoardContainer(
                accent: activeColor,
                padding: const EdgeInsets.all(6),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) =>
                      _handleBoardTap(details.localPosition, boardSize),
                  child: SizedBox(
                    width: boardSize.width,
                    height: boardSize.height,
                    child: CustomPaint(
                      painter: _HexBoardPainter(
                        board: _engine.board,
                        winPath: _engine.winPath.toSet(),
                        lastMove: _engine.lastMove,
                        hexGeometry: _hexGeometry,
                        hexCenter: _hexCenter,
                      ),
                    ),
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

class _HexBoardPainter extends CustomPainter {
  _HexBoardPainter({
    required this.board,
    required this.winPath,
    required this.lastMove,
    required this.hexGeometry,
    required this.hexCenter,
  });

  final List<List<int>> board;
  final Set<math.Point<int>> winPath;
  final math.Point<int>? lastMove;
  final ({double radius, double originX, double originY}) Function(Size)
      hexGeometry;
  final Offset Function(int r, int c, double radius, double ox, double oy)
      hexCenter;

  Path _buildHexPath(Offset center, double r) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final angle = (math.pi / 180) * (60 * i - 30);
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final geo = hexGeometry(size);
    final r = geo.radius;

    // Border edge guides: Cyan top/bottom, Coral left/right
    final topStart = hexCenter(0, 0, r, geo.originX, geo.originY);
    final topEnd = hexCenter(0, HexEngine.size - 1, r, geo.originX, geo.originY);
    final botStart =
        hexCenter(HexEngine.size - 1, 0, r, geo.originX, geo.originY);
    final botEnd = hexCenter(
        HexEngine.size - 1, HexEngine.size - 1, r, geo.originX, geo.originY);

    final cyanEdge = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.75)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      topStart.translate(-r * 0.5, -r * 1.05),
      topEnd.translate(r * 0.5, -r * 1.05),
      cyanEdge,
    );
    canvas.drawLine(
      botStart.translate(-r * 0.5, r * 1.05),
      botEnd.translate(r * 0.5, r * 1.05),
      cyanEdge,
    );

    final coralEdge = Paint()
      ..color = ArcadeColors.coral.withValues(alpha: 0.75)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      topStart.translate(-r * 0.95, -r * 0.4),
      botStart.translate(-r * 0.95, r * 0.4),
      coralEdge,
    );
    canvas.drawLine(
      topEnd.translate(r * 0.95, -r * 0.4),
      botEnd.translate(r * 0.95, r * 0.4),
      coralEdge,
    );

    for (int row = 0; row < HexEngine.size; row++) {
      for (int col = 0; col < HexEngine.size; col++) {
        final center = hexCenter(row, col, r, geo.originX, geo.originY);
        final hexPath = _buildHexPath(center, r * 0.94);
        final owner = board[row][col];
        final isWin = winPath.contains(math.Point<int>(row, col));
        final isLast = lastMove == math.Point<int>(row, col);

        final fillColor = owner == -1
            ? ArcadeColors.bgSurface
            : ArcadeColors.playerColor(owner)
                .withValues(alpha: isWin ? 0.88 : 0.45);
        canvas.drawPath(hexPath, Paint()..color = fillColor);

        final borderPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isWin ? 2.6 : 1.1
          ..color = isWin
              ? Colors.white
              : owner == -1
                  ? ArcadeColors.borderSubtle
                  : ArcadeColors.playerColor(owner);
        canvas.drawPath(hexPath, borderPaint);

        if (owner != -1) {
          final stoneColor = ArcadeColors.playerColor(owner);
          canvas.drawCircle(
            center,
            r * 0.46,
            Paint()
              ..color = stoneColor
              ..maskFilter = isWin
                  ? const MaskFilter.blur(BlurStyle.normal, 4)
                  : null,
          );
          if (isLast || isWin) {
            canvas.drawCircle(
              center,
              r * 0.18,
              Paint()..color = Colors.white,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HexBoardPainter oldDelegate) => true;
}

// ============================================================================
// 4. GOMOKU 5-ROW (GameId.gomoku)
// ============================================================================

class _GomokuSnapshot {
  const _GomokuSnapshot({
    required this.board,
    required this.currentPlayer,
    required this.moveCount,
    required this.stoneCounts,
  });

  final List<List<int>> board;
  final int currentPlayer;
  final int moveCount;
  final List<int> stoneCounts;
}

class GomokuEngine {
  GomokuEngine({this.vsBot = false})
      : board = List<List<int>>.generate(
          size,
          (_) => List<int>.filled(size, -1),
        ),
        stoneCounts = <int>[0, 0];

  static const int size = 11;
  static const List<List<int>> _axes = <List<int>>[
    <int>[0, 1],
    <int>[1, 0],
    <int>[1, 1],
    <int>[1, -1],
  ];

  bool vsBot;
  List<List<int>> board;
  int currentPlayer = 0;
  int moveCount = 0;
  List<int> stoneCounts;
  bool isFinished = false;
  int? winnerIndex;
  List<math.Point<int>> winLine = <math.Point<int>>[];
  math.Point<int>? lastMove;
  final List<_GomokuSnapshot> _undoStack = <_GomokuSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, -1),
    );
    currentPlayer = 0;
    moveCount = 0;
    stoneCounts = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
    winLine = <math.Point<int>>[];
    lastMove = null;
    _undoStack.clear();
  }

  bool play(int r, int c) {
    if (isFinished) return false;
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    if (board[r][c] != -1) return false;

    _undoStack.add(
      _GomokuSnapshot(
        board: <List<int>>[for (final row in board) List<int>.from(row)],
        currentPlayer: currentPlayer,
        moveCount: moveCount,
        stoneCounts: List<int>.from(stoneCounts),
      ),
    );

    board[r][c] = currentPlayer;
    stoneCounts[currentPlayer]++;
    moveCount++;
    lastMove = math.Point<int>(r, c);

    final line = _checkWinFrom(r, c, currentPlayer);
    if (line != null) {
      isFinished = true;
      winnerIndex = currentPlayer;
      winLine = line;
    } else if (moveCount >= size * size) {
      isFinished = true;
      winnerIndex = null;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    board = snap.board;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    stoneCounts = snap.stoneCounts;
    isFinished = false;
    winnerIndex = null;
    winLine = <math.Point<int>>[];
    lastMove = null;
    return true;
  }

  List<math.Point<int>>? _checkWinFrom(int r, int c, int player) {
    for (final axis in _axes) {
      final dr = axis[0];
      final dc = axis[1];
      final line = <math.Point<int>>[math.Point<int>(r, c)];

      for (int step = 1; step < 5; step++) {
        final nr = r + dr * step;
        final nc = c + dc * step;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) break;
        if (board[nr][nc] != player) break;
        line.add(math.Point<int>(nr, nc));
      }
      for (int step = 1; step < 5; step++) {
        final nr = r - dr * step;
        final nc = c - dc * step;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) break;
        if (board[nr][nc] != player) break;
        line.insert(0, math.Point<int>(nr, nc));
      }
      if (line.length >= 5) return line;
    }
    return null;
  }

  /// Evaluates the threat-space score of placing [player] at (r, c).
  int _evaluatePointThreat(int r, int c, int player) {
    board[r][c] = player;
    int score = 0;
    int openThrees = 0;
    int closedFours = 0;

    for (final axis in _axes) {
      final dr = axis[0];
      final dc = axis[1];
      int count = 1;
      bool openPos = false;
      bool openNeg = false;

      int step = 1;
      while (true) {
        final nr = r + dr * step;
        final nc = c + dc * step;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) break;
        if (board[nr][nc] == player) {
          count++;
          step++;
        } else {
          openPos = board[nr][nc] == -1;
          break;
        }
      }

      step = 1;
      while (true) {
        final nr = r - dr * step;
        final nc = c - dc * step;
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) break;
        if (board[nr][nc] == player) {
          count++;
          step++;
        } else {
          openNeg = board[nr][nc] == -1;
          break;
        }
      }

      final openEnds = (openPos ? 1 : 0) + (openNeg ? 1 : 0);
      if (count >= 5) {
        score += 1000000;
      } else if (count == 4) {
        if (openEnds == 2) {
          score += 120000;
        } else if (openEnds == 1) {
          closedFours++;
          score += 14000;
        }
      } else if (count == 3) {
        if (openEnds == 2) {
          openThrees++;
          score += 10000;
        } else if (openEnds == 1) {
          score += 1200;
        }
      } else if (count == 2) {
        if (openEnds == 2) {
          score += 450;
        } else if (openEnds == 1) {
          score += 80;
        }
      } else {
        score += openEnds * 10;
      }
    }

    // Double-threat fork bonuses (open-3 + open-3, or open-3 + closed-4)
    if (openThrees >= 2 || (openThrees >= 1 && closedFours >= 1) || closedFours >= 2) {
      score += 45000;
    }

    board[r][c] = -1;
    return score;
  }

  List<math.Point<int>> _candidateMoves() {
    if (moveCount == 0) return const <math.Point<int>>[math.Point<int>(5, 5)];
    final candidates = <math.Point<int>>{};
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == -1) continue;
        for (int dr = -2; dr <= 2; dr++) {
          for (int dc = -2; dc <= 2; dc++) {
            final nr = r + dr;
            final nc = c + dc;
            if (nr >= 0 &&
                nr < size &&
                nc >= 0 &&
                nc < size &&
                board[nr][nc] == -1) {
              candidates.add(math.Point<int>(nr, nc));
            }
          }
        }
      }
    }
    return candidates.toList();
  }

  math.Point<int>? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final candidates = _candidateMoves();
    if (candidates.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      // Easy: occasionally spots 5-in-a-row, otherwise noisy pick among top 8
      final scored = <({math.Point<int> p, int s})>[];
      for (final p in candidates) {
        final off = _evaluatePointThreat(p.x, p.y, 1);
        final def = _evaluatePointThreat(p.x, p.y, 0);
        scored.add((p: p, s: off + (def ~/ 2) + random.nextInt(400)));
      }
      scored.sort((a, b) => b.s.compareTo(a.s));
      final pool = scored.take(math.min(6, scored.length)).toList();
      return pool[random.nextInt(pool.length)].p;
    }

    // Immediate win or block check
    math.Point<int>? urgentBlock;
    int bestBlockThreat = 0;
    final ranked = <({math.Point<int> p, int score})>[];

    for (final p in candidates) {
      final botThreat = _evaluatePointThreat(p.x, p.y, 1);
      if (botThreat >= 1000000) return p; // Win immediately

      final humanThreat = _evaluatePointThreat(p.x, p.y, 0);
      if (humanThreat >= 1000000 && humanThreat > bestBlockThreat) {
        bestBlockThreat = humanThreat;
        urgentBlock = p;
      }

      final centerBias = 20 - ((p.x - 5).abs() + (p.y - 5).abs()) * 2;
      final combined = botThreat + (humanThreat * 1.12).round() + centerBias;
      ranked.add((p: p, score: combined));
    }

    if (urgentBlock != null) return urgentBlock;

    ranked.sort((a, b) => b.score.compareTo(a.score));
    if (difficulty == BotDifficulty.hard) {
      return ranked.first.p;
    }

    // Super Hard: 2-ply threat-space search on top 8 candidates
    final top = ranked.take(math.min(8, ranked.length)).toList();
    int bestNet = -99999999;
    math.Point<int> bestMove = top.first.p;

    for (final entry in top) {
      final p = entry.p;
      board[p.x][p.y] = 1;
      final immediate = _evaluateBoardThreatDiff();

      // Human's best reply among local candidates
      int worstReply = 99999999;
      final replies = _candidateMoves();
      final replyScores = <({math.Point<int> p, int s})>[];
      for (final rp in replies) {
        final s = _evaluatePointThreat(rp.x, rp.y, 0) +
            _evaluatePointThreat(rp.x, rp.y, 1);
        replyScores.add((p: rp, s: s));
      }
      replyScores.sort((a, b) => b.s.compareTo(a.s));

      for (final rep in replyScores.take(math.min(6, replyScores.length))) {
        final rp = rep.p;
        if (_evaluatePointThreat(rp.x, rp.y, 0) >= 1000000) {
          worstReply = -900000;
          break;
        }
        board[rp.x][rp.y] = 0;
        final val = _evaluateBoardThreatDiff();
        board[rp.x][rp.y] = -1;
        if (val < worstReply) worstReply = val;
      }
      board[p.x][p.y] = -1;

      final total = (immediate ~/ 3) + worstReply + entry.score ~/ 25;
      if (total > bestNet) {
        bestNet = total;
        bestMove = p;
      }
    }
    return bestMove;
  }

  int _evaluateBoardThreatDiff() {
    int botMax = 0;
    int humanMax = 0;
    for (final p in _candidateMoves()) {
      final b = _evaluatePointThreat(p.x, p.y, 1);
      if (b > botMax) botMax = b;
      final h = _evaluatePointThreat(p.x, p.y, 0);
      if (h > humanMax) humanMax = h;
    }
    return botMax - (humanMax * 1.15).round();
  }
}

class GomokuScreen extends StatefulWidget {
  const GomokuScreen({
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
  State<GomokuScreen> createState() => _GomokuScreenState();
}

class _GomokuScreenState extends State<GomokuScreen> {
  late GomokuEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.gomoku);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = GomokuEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'gom_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.gomoku);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _playIntersection(move.x, move.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _playIntersection(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.play(r, c)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);

    setState(() {
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.gomoku,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.stoneCounts),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) _engine.undo();
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {});
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'gom_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  void _onTapBoard(Offset pos, double side) {
    const n = GomokuEngine.size;
    final pad = side * 0.055;
    final step = (side - pad * 2) / (n - 1);
    final c = ((pos.dx - pad) / step).round().clamp(0, n - 1);
    final r = ((pos.dy - pad) / step).round().clamp(0, n - 1);
    _playIntersection(r, c);
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.gomoku);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is scanning 5-in-a-row threats...'
            : 'Tap any 11×11 intersection to align 5 stones';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.stoneCounts,
      vsBot: _engine.vsBot,
      scoreUnit: ' stones',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'All 121 intersections filled — Draw!'
          : '$winnerName connected 5 in a row!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth, constraints.maxHeight)
              .clamp(240.0, 440.0);

          return _StrategyBoardContainer(
            accent: activeColor,
            padding: const EdgeInsets.all(8),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _onTapBoard(d.localPosition, side - 16),
              child: SizedBox(
                width: side - 16,
                height: side - 16,
                child: CustomPaint(
                  painter: _GomokuPainter(
                    board: _engine.board,
                    winLine: _engine.winLine,
                    lastMove: _engine.lastMove,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GomokuPainter extends CustomPainter {
  _GomokuPainter({
    required this.board,
    required this.winLine,
    required this.lastMove,
  });

  final List<List<int>> board;
  final List<math.Point<int>> winLine;
  final math.Point<int>? lastMove;

  @override
  void paint(Canvas canvas, Size size) {
    const n = GomokuEngine.size;
    final side = size.width;
    final pad = side * 0.055;
    final step = (side - pad * 2) / (n - 1);

    final gridPaint = Paint()
      ..color = ArcadeColors.borderBright.withValues(alpha: 0.25)
      ..strokeWidth = 1.0;

    for (int i = 0; i < n; i++) {
      final offset = pad + i * step;
      canvas.drawLine(
        Offset(pad, offset),
        Offset(side - pad, offset),
        gridPaint,
      );
      canvas.drawLine(
        Offset(offset, pad),
        Offset(offset, side - pad),
        gridPaint,
      );
    }

    // Star points
    const stars = <List<int>>[
      <int>[2, 2],
      <int>[2, 8],
      <int>[5, 5],
      <int>[8, 2],
      <int>[8, 8],
    ];
    final starPaint = Paint()
      ..color = ArcadeColors.textMuted.withValues(alpha: 0.65);
    for (final s in stars) {
      canvas.drawCircle(
        Offset(pad + s[1] * step, pad + s[0] * step),
        3.2,
        starPaint,
      );
    }

    // Glowing win line behind stones
    if (winLine.length >= 2) {
      final first = winLine.first;
      final last = winLine.last;
      final p1 = Offset(pad + first.y * step, pad + first.x * step);
      final p2 = Offset(pad + last.y * step, pad + last.x * step);
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = ArcadeColors.amber.withValues(alpha: 0.7)
          ..strokeWidth = step * 0.42
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }

    final winSet = winLine.toSet();
    final stoneRadius = step * 0.41;

    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        final owner = board[r][c];
        if (owner == -1) continue;
        final center = Offset(pad + c * step, pad + r * step);
        final color = ArcadeColors.playerColor(owner);
        final isWin = winSet.contains(math.Point<int>(r, c));
        final isLast = lastMove == math.Point<int>(r, c);

        if (isWin) {
          canvas.drawCircle(
            center,
            stoneRadius * 1.25,
            Paint()
              ..color = ArcadeColors.amber.withValues(alpha: 0.45)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
        }

        canvas.drawCircle(
          center,
          stoneRadius,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.35, -0.35),
              colors: <Color>[
                Colors.white.withValues(alpha: 0.85),
                color,
                color.withValues(alpha: 0.65),
              ],
            ).createShader(Rect.fromCircle(center: center, radius: stoneRadius)),
        );

        if (isWin) {
          canvas.drawCircle(
            center,
            stoneRadius,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0
              ..color = Colors.white,
          );
        } else if (isLast) {
          canvas.drawCircle(
            center,
            stoneRadius * 0.34,
            Paint()..color = Colors.white,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GomokuPainter oldDelegate) => true;
}

// ============================================================================
// 5. WALL MAZE DUEL / PATH DUEL (GameId.pathDuel)
// ============================================================================

class _WallSpec {
  const _WallSpec({
    required this.r,
    required this.c,
    required this.horizontal,
    required this.owner,
  });

  final int r;
  final int c;
  final bool horizontal;
  final int owner;
}

class PathDuelEngine {
  PathDuelEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 7;

  bool vsBot;
  late List<math.Point<int>> pawns;
  late List<int> wallsLeft;
  late List<List<bool>> hWalls; // 6x6: blocks vertical edge (r,c)<->(r+1,c) & (r,c+1)<->(r+1,c+1)
  late List<List<bool>> vWalls; // 6x6: blocks horiz edge (r,c)<->(r,c+1) & (r+1,c)<->(r+1,c+1)
  final List<_WallSpec> placedWalls = <_WallSpec>[];

  int currentPlayer = 0; // P0 starts (6,3) -> goal row 0; P1 starts (0,3) -> goal row 6
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    pawns = <math.Point<int>>[
      const math.Point<int>(6, 3),
      const math.Point<int>(0, 3),
    ];
    wallsLeft = <int>[6, 6];
    hWalls = List<List<bool>>.generate(
      size - 1,
      (_) => List<bool>.filled(size - 1, false),
    );
    vWalls = List<List<bool>>.generate(
      size - 1,
      (_) => List<bool>.filled(size - 1, false),
    );
    placedWalls.clear();
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  bool _isStepBlocked(int r1, int c1, int r2, int c2) {
    if (r2 < 0 || r2 >= size || c2 < 0 || c2 >= size) return true;
    final dr = r2 - r1;
    final dc = c2 - c1;
    if (dr.abs() + dc.abs() != 1) return true;

    if (dr == 1) {
      // Moving down across border row r1
      if (c1 < size - 1 && hWalls[r1][c1]) return true;
      if (c1 - 1 >= 0 && hWalls[r1][c1 - 1]) return true;
    } else if (dr == -1) {
      // Moving up across border row r2
      if (c1 < size - 1 && hWalls[r2][c1]) return true;
      if (c1 - 1 >= 0 && hWalls[r2][c1 - 1]) return true;
    } else if (dc == 1) {
      // Moving right across border col c1
      if (r1 < size - 1 && vWalls[r1][c1]) return true;
      if (r1 - 1 >= 0 && vWalls[r1 - 1][c1]) return true;
    } else if (dc == -1) {
      // Moving left across border col c2
      if (r1 < size - 1 && vWalls[r1][c2]) return true;
      if (r1 - 1 >= 0 && vWalls[r1 - 1][c2]) return true;
    }
    return false;
  }

  List<math.Point<int>> legalPawnMoves(int player) {
    final me = pawns[player];
    final opp = pawns[1 - player];
    final moves = <math.Point<int>>[];

    for (final d in const <List<int>>[
      <int>[-1, 0],
      <int>[1, 0],
      <int>[0, -1],
      <int>[0, 1],
    ]) {
      final nr = me.x + d[0];
      final nc = me.y + d[1];
      if (_isStepBlocked(me.x, me.y, nr, nc)) continue;

      if (nr == opp.x && nc == opp.y) {
        // Quoridor jump over opponent if unblocked, else diagonal side-step
        final jr = nr + d[0];
        final jc = nc + d[1];
        if (!_isStepBlocked(nr, nc, jr, jc)) {
          moves.add(math.Point<int>(jr, jc));
        } else {
          for (final side in const <List<int>>[
            <int>[-1, 0],
            <int>[1, 0],
            <int>[0, -1],
            <int>[0, 1],
          ]) {
            if (side[0] == -d[0] && side[1] == -d[1]) continue;
            if (side[0] == d[0] && side[1] == d[1]) continue;
            final sr = nr + side[0];
            final sc = nc + side[1];
            if (!_isStepBlocked(nr, nc, sr, sc)) {
              moves.add(math.Point<int>(sr, sc));
            }
          }
        }
      } else {
        moves.add(math.Point<int>(nr, nc));
      }
    }
    return moves;
  }

  int? bfsGoalDistance(int player) {
    final goalRow = player == 0 ? 0 : size - 1;
    final start = pawns[player];
    if (start.x == goalRow) return 0;

    final dist = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, -1),
    );
    final queue = Queue<math.Point<int>>()..add(start);
    dist[start.x][start.y] = 0;

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      final d = dist[cur.x][cur.y];
      if (cur.x == goalRow) return d;

      for (final dir in const <List<int>>[
        <int>[-1, 0],
        <int>[1, 0],
        <int>[0, -1],
        <int>[0, 1],
      ]) {
        final nr = cur.x + dir[0];
        final nc = cur.y + dir[1];
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        if (dist[nr][nc] != -1) continue;
        if (_isStepBlocked(cur.x, cur.y, nr, nc)) continue;
        dist[nr][nc] = d + 1;
        queue.add(math.Point<int>(nr, nc));
      }
    }
    return null;
  }

  bool canPlaceWall(int player, int wr, int wc, {required bool horizontal}) {
    if (wallsLeft[player] <= 0) return false;
    if (wr < 0 || wr >= size - 1 || wc < 0 || wc >= size - 1) return false;

    if (horizontal) {
      if (hWalls[wr][wc] || vWalls[wr][wc]) return false;
      if (wc - 1 >= 0 && hWalls[wr][wc - 1]) return false;
      if (wc + 1 < size - 1 && hWalls[wr][wc + 1]) return false;
      hWalls[wr][wc] = true;
    } else {
      if (vWalls[wr][wc] || hWalls[wr][wc]) return false;
      if (wr - 1 >= 0 && vWalls[wr - 1][wc]) return false;
      if (wr + 1 < size - 1 && vWalls[wr + 1][wc]) return false;
      vWalls[wr][wc] = true;
    }

    final validPaths = bfsGoalDistance(0) != null && bfsGoalDistance(1) != null;

    if (horizontal) {
      hWalls[wr][wc] = false;
    } else {
      vWalls[wr][wc] = false;
    }
    return validPaths;
  }

  bool movePawn(int r, int c) {
    if (isFinished) return false;
    final target = math.Point<int>(r, c);
    if (!legalPawnMoves(currentPlayer).contains(target)) return false;

    pawns[currentPlayer] = target;
    moveCount++;

    final goalRow = currentPlayer == 0 ? 0 : size - 1;
    if (target.x == goalRow) {
      isFinished = true;
      winnerIndex = currentPlayer;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  bool placeWall(int wr, int wc, {required bool horizontal}) {
    if (isFinished) return false;
    if (!canPlaceWall(currentPlayer, wr, wc, horizontal: horizontal)) {
      return false;
    }
    if (horizontal) {
      hWalls[wr][wc] = true;
    } else {
      vWalls[wr][wc] = true;
    }
    wallsLeft[currentPlayer]--;
    placedWalls.add(
      _WallSpec(r: wr, c: wc, horizontal: horizontal, owner: currentPlayer),
    );
    moveCount++;
    currentPlayer = 1 - currentPlayer;
    return true;
  }

  List<int> progressScores() {
    final d0 = bfsGoalDistance(0) ?? 6;
    final d1 = bfsGoalDistance(1) ?? 6;
    return <int>[
      (isFinished && winnerIndex == 0) ? 7 : (6 - d0).clamp(0, 6),
      (isFinished && winnerIndex == 1) ? 7 : (6 - d1).clamp(0, 6),
    ];
  }

  ({bool isWall, int r, int c, bool horizontal})? chooseBotAction(
    BotDifficulty difficulty, [
    math.Random? rng,
  ]) {
    final random = rng ?? math.Random();
    final pawnMoves = legalPawnMoves(1);
    if (pawnMoves.isEmpty) return null;

    // Immediate win move
    for (final m in pawnMoves) {
      if (m.x == size - 1) {
        return (isWall: false, r: m.x, c: m.y, horizontal: false);
      }
    }

    if (difficulty == BotDifficulty.easy) {
      if (wallsLeft[1] > 0 && random.nextDouble() < 0.18) {
        final wr = random.nextInt(size - 1);
        final wc = random.nextInt(size - 1);
        final horiz = random.nextBool();
        if (canPlaceWall(1, wr, wc, horizontal: horiz)) {
          return (isWall: true, r: wr, c: wc, horizontal: horiz);
        }
      }
      // 60% shortest-path step, 40% random
      if (random.nextDouble() < 0.6) {
        math.Point<int> best = pawnMoves.first;
        int bestDist = 999;
        for (final m in pawnMoves) {
          final old = pawns[1];
          pawns[1] = m;
          final d = bfsGoalDistance(1) ?? 999;
          pawns[1] = old;
          if (d < bestDist) {
            bestDist = d;
            best = m;
          }
        }
        return (isWall: false, r: best.x, c: best.y, horizontal: false);
      }
      final pick = pawnMoves[random.nextInt(pawnMoves.length)];
      return (isWall: false, r: pick.x, c: pick.y, horizontal: false);
    }

    final curD0 = bfsGoalDistance(0) ?? 12;
    final curD1 = bfsGoalDistance(1) ?? 12;

    double bestScore = -1e9;
    ({bool isWall, int r, int c, bool horizontal}) bestAction =
        (isWall: false, r: pawnMoves.first.x, c: pawnMoves.first.y, horizontal: false);

    // Evaluate pawn moves
    for (final m in pawnMoves) {
      final old = pawns[1];
      pawns[1] = m;
      final newD1 = bfsGoalDistance(1) ?? 99;
      pawns[1] = old;
      final score = (curD0 - newD1) * 10.0 +
          (m.x - old.x) * 0.4 +
          (difficulty == BotDifficulty.hard ? random.nextDouble() * 1.5 : 0.2);
      if (score > bestScore) {
        bestScore = score;
        bestAction = (isWall: false, r: m.x, c: m.y, horizontal: false);
      }
    }

    // Evaluate candidate wall placements (especially near human pawn)
    if (wallsLeft[1] > 0) {
      final hp = pawns[0];
      for (int wr = 0; wr < size - 1; wr++) {
        for (int wc = 0; wc < size - 1; wc++) {
          if (difficulty == BotDifficulty.hard &&
              ((wr - hp.x).abs() > 2 || (wc - hp.y).abs() > 2)) {
            continue;
          }
          for (final horiz in const <bool>[true, false]) {
            if (!canPlaceWall(1, wr, wc, horizontal: horiz)) continue;
            if (horiz) {
              hWalls[wr][wc] = true;
            } else {
              vWalls[wr][wc] = true;
            }
            final newD0 = bfsGoalDistance(0) ?? curD0;
            final newD1 = bfsGoalDistance(1) ?? curD1;
            if (horiz) {
              hWalls[wr][wc] = false;
            } else {
              vWalls[wr][wc] = false;
            }

            final gain0 = newD0 - curD0;
            final loss1 = newD1 - curD1;
            if (gain0 <= 0) continue;

            // Only spend a wall when it significantly delays opponent
            final wallCost = (curD1 <= curD0) ? 1.8 : 0.9;
            final score = (newD0 - newD1) * 10.0 -
                wallCost * 6.0 -
                loss1 * 4.0 +
                (difficulty == BotDifficulty.hard ? random.nextDouble() * 1.8 : 0.0);

            if (score > bestScore) {
              bestScore = score;
              bestAction = (isWall: true, r: wr, c: wc, horizontal: horiz);
            }
          }
        }
      }
    }

    return bestAction;
  }
}

enum _PathDuelTool { move, wallH, wallV }

class PathDuelScreen extends StatefulWidget {
  const PathDuelScreen({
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
  State<PathDuelScreen> createState() => _PathDuelScreenState();
}

class _PathDuelScreenState extends State<PathDuelScreen> {
  late PathDuelEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  _PathDuelTool _tool = _PathDuelTool.move;
  math.Point<int>? _previewWall;
  bool _previewWallValid = false;
  String? _errorHint;

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.pathDuel);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = PathDuelEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'pdu_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.pathDuel);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted || _engine.isFinished) return;
        final action = _engine.chooseBotAction(_difficulty);
        if (action == null) return;
        if (action.isWall) {
          _applyWall(action.r, action.c, action.horizontal, fromBot: true);
        } else {
          _applyMove(action.r, action.c, fromBot: true);
        }
      });
    }
  }

  Future<void> _onFinishMatch() async {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0
          ? ArcadeSfx.lose
          : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.pathDuel,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: _engine.progressScores(),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (mounted) setState(() => _isNewHighScore = isNew);
  }

  Future<void> _applyMove(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.movePawn(r, c)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      _previewWall = null;
      _errorHint = null;
      _tool = _PathDuelTool.move;
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      await _onFinishMatch();
    } else {
      _maybeTriggerBot();
    }
  }

  Future<void> _applyWall(
    int wr,
    int wc,
    bool horiz, {
    bool fromBot = false,
  }) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.placeWall(wr, wc, horizontal: horiz)) {
      if (!fromBot) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        setState(() => _errorHint = 'Wall cannot overlap or block all paths!');
      }
      return;
    }

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    setState(() {
      _previewWall = null;
      _errorHint = null;
      _tool = _PathDuelTool.move;
    });
    _maybeTriggerBot();
  }

  void _handleBoardTap(Offset pos, double side) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    const n = PathDuelEngine.size;
    final cell = side / n;

    if (_tool == _PathDuelTool.move) {
      final r = (pos.dy / cell).floor().clamp(0, n - 1);
      final c = (pos.dx / cell).floor().clamp(0, n - 1);
      _applyMove(r, c);
      return;
    }

    // Wall anchor at intersection (wr, wc) where center is ((wc+1)*cell, (wr+1)*cell)
    final wr = ((pos.dy / cell) - 1.0).round().clamp(0, n - 2);
    final wc = ((pos.dx / cell) - 1.0).round().clamp(0, n - 2);
    final horiz = _tool == _PathDuelTool.wallH;
    final tapped = math.Point<int>(wr, wc);

    if (_previewWall == tapped && _previewWallValid) {
      _applyWall(wr, wc, horiz);
      return;
    }

    final valid =
        _engine.canPlaceWall(_engine.currentPlayer, wr, wc, horizontal: horiz);
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    setState(() {
      _previewWall = tapped;
      _previewWallValid = valid;
      _errorHint = valid
          ? 'Tap CONFIRM WALL (or tap anchor again) to place'
          : 'Illegal wall: overlaps or traps a pawn without a path!';
    });
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'pdu_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _tool = _PathDuelTool.move;
      _previewWall = null;
      _errorHint = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pathDuel);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final wallsAvail = _engine.wallsLeft[_engine.currentPlayer];

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is computing shortest BFS route...'
            : _errorHint ??
                (_tool == _PathDuelTool.move
                    ? 'Tap a highlighted square to step · Walls left: $wallsAvail'
                    : 'Tap near a grid intersection to preview 2-cell wall');

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.progressScores(),
      vsBot: _engine.vsBot,
      scoreUnit: '/7',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: '$winnerName reached the opposite baseline first!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 108)
              .clamp(210.0, 380.0);
          final legalMoves = _engine.legalPawnMoves(_engine.currentPlayer).toSet();

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    _ActionPillButton(
                      label: 'MOVE PAWN',
                      icon: Icons.directions_run_rounded,
                      color: activeColor,
                      selected: _tool == _PathDuelTool.move,
                      onTap: isBotTurn
                          ? null
                          : () => setState(() {
                                _tool = _PathDuelTool.move;
                                _previewWall = null;
                                _errorHint = null;
                              }),
                    ),
                    _ActionPillButton(
                      label: 'H-WALL ($wallsAvail)',
                      icon: Icons.horizontal_rule_rounded,
                      color: ArcadeColors.amber,
                      selected: _tool == _PathDuelTool.wallH,
                      onTap: isBotTurn || wallsAvail <= 0
                          ? null
                          : () => setState(() {
                                _tool = _PathDuelTool.wallH;
                                _previewWall = null;
                                _errorHint = null;
                              }),
                    ),
                    _ActionPillButton(
                      label: 'V-WALL ($wallsAvail)',
                      icon: Icons.height_rounded,
                      color: ArcadeColors.amber,
                      selected: _tool == _PathDuelTool.wallV,
                      onTap: isBotTurn || wallsAvail <= 0
                          ? null
                          : () => setState(() {
                                _tool = _PathDuelTool.wallV;
                                _previewWall = null;
                                _errorHint = null;
                              }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _StrategyBoardContainer(
                  accent: activeColor,
                  padding: const EdgeInsets.all(8),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _handleBoardTap(d.localPosition, side),
                    child: SizedBox(
                      width: side,
                      height: side,
                      child: CustomPaint(
                        painter: _PathDuelPainter(
                          engine: _engine,
                          legalMoves:
                              _tool == _PathDuelTool.move && !isBotTurn
                                  ? legalMoves
                                  : const <math.Point<int>>{},
                          showWallAnchors:
                              _tool != _PathDuelTool.move && !isBotTurn,
                          previewWall: _previewWall,
                          previewHorizontal: _tool == _PathDuelTool.wallH,
                          previewValid: _previewWallValid,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_previewWall != null &&
                    _tool != _PathDuelTool.move &&
                    !isBotTurn) ...<Widget>[
                  const SizedBox(height: 8),
                  ArcadeButton(
                    label: _previewWallValid
                        ? 'CONFIRM WALL'
                        : 'INVALID WALL (BLOCKS PATH)',
                    icon: _previewWallValid
                        ? Icons.check_rounded
                        : Icons.block_rounded,
                    color: _previewWallValid
                        ? ArcadeColors.emerald
                        : ArcadeColors.coral,
                    compact: true,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: _previewWallValid
                        ? () => _applyWall(
                              _previewWall!.x,
                              _previewWall!.y,
                              _tool == _PathDuelTool.wallH,
                            )
                        : null,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PathDuelPainter extends CustomPainter {
  _PathDuelPainter({
    required this.engine,
    required this.legalMoves,
    required this.showWallAnchors,
    required this.previewWall,
    required this.previewHorizontal,
    required this.previewValid,
  });

  final PathDuelEngine engine;
  final Set<math.Point<int>> legalMoves;
  final bool showWallAnchors;
  final math.Point<int>? previewWall;
  final bool previewHorizontal;
  final bool previewValid;

  @override
  void paint(Canvas canvas, Size size) {
    const n = PathDuelEngine.size;
    final cell = size.width / n;

    // Goal edge highlight bands: Row 0 for Cyan, Row 6 for Coral
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, cell),
      Paint()..color = ArcadeColors.cyan.withValues(alpha: 0.12),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, (n - 1) * cell, size.width, cell),
      Paint()..color = ArcadeColors.coral.withValues(alpha: 0.12),
    );

    // Grid cells
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        final rect = Rect.fromLTWH(c * cell + 2, r * cell + 2, cell - 4, cell - 4);
        final isLegal = legalMoves.contains(math.Point<int>(r, c));
        final activeColor = ArcadeColors.playerColor(engine.currentPlayer);

        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          Paint()
            ..color = isLegal
                ? activeColor.withValues(alpha: 0.24)
                : ArcadeColors.bgSurface,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isLegal ? 1.6 : 0.8
            ..color = isLegal ? activeColor : ArcadeColors.borderSubtle,
        );
        if (isLegal) {
          canvas.drawCircle(
            rect.center,
            cell * 0.14,
            Paint()..color = activeColor,
          );
        }
      }
    }

    // Wall anchor dots in wall placement mode
    if (showWallAnchors) {
      for (int wr = 0; wr < n - 1; wr++) {
        for (int wc = 0; wc < n - 1; wc++) {
          final center = Offset((wc + 1) * cell, (wr + 1) * cell);
          canvas.drawCircle(
            center,
            3.2,
            Paint()..color = ArcadeColors.amber.withValues(alpha: 0.48),
          );
        }
      }
    }

    // Placed walls
    for (final w in engine.placedWalls) {
      _drawWall(
        canvas,
        cell,
        w.r,
        w.c,
        w.horizontal,
        ArcadeColors.playerColor(w.owner),
      );
    }

    // Wall preview
    if (previewWall != null) {
      _drawWall(
        canvas,
        cell,
        previewWall!.x,
        previewWall!.y,
        previewHorizontal,
        previewValid ? ArcadeColors.emerald : ArcadeColors.coral,
        dashedGlow: true,
      );
    }

    // Pawns
    for (int p = 0; p < 2; p++) {
      final pos = engine.pawns[p];
      final center = Offset((pos.y + 0.5) * cell, (pos.x + 0.5) * cell);
      final color = ArcadeColors.playerColor(p);
      canvas.drawCircle(
        center,
        cell * 0.34,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        center,
        cell * 0.29,
        Paint()..color = color,
      );
      canvas.drawCircle(
        center,
        cell * 0.13,
        Paint()..color = Colors.white,
      );
    }
  }

  void _drawWall(
    Canvas canvas,
    double cell,
    int wr,
    int wc,
    bool horizontal,
    Color color, {
    bool dashedGlow = false,
  }) {
    final thickness = math.max(5.0, cell * 0.14);
    final rect = horizontal
        ? Rect.fromLTWH(
            wc * cell + 3,
            (wr + 1) * cell - thickness / 2,
            cell * 2 - 6,
            thickness,
          )
        : Rect.fromLTWH(
            (wc + 1) * cell - thickness / 2,
            wr * cell + 3,
            thickness,
            cell * 2 - 6,
          );
    if (dashedGlow) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(2), const Radius.circular(6)),
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _PathDuelPainter oldDelegate) => true;
}

// ============================================================================
// 6. TOWER OF HANOI (GameId.towerOfHanoi)
// ============================================================================

class TowerOfHanoiEngine {
  TowerOfHanoiEngine({
    this.discCount = 4,
    this.vsBot = false,
  }) {
    reset(nextDiscCount: discCount, nextVsBot: vsBot);
  }

  int discCount;
  bool vsBot;
  late List<List<int>> pegs; // Largest disc = discCount, smallest = 1
  int currentTurnPlayer = 0; // P0 completes full solve, then P1 completes full solve
  late List<int> playerMoves;
  late List<bool> playerSolved;
  int? selectedPeg;
  bool isFinished = false;
  int? winnerIndex;

  int get optimalMoves => (1 << discCount) - 1;
  int get totalMoves => playerMoves[0] + playerMoves[1];

  void reset({int? nextDiscCount, bool? nextVsBot}) {
    if (nextDiscCount != null) discCount = nextDiscCount.clamp(4, 5);
    if (nextVsBot != null) vsBot = nextVsBot;
    _resetStack();
    currentTurnPlayer = 0;
    playerMoves = <int>[0, 0];
    playerSolved = <bool>[false, false];
    isFinished = false;
    winnerIndex = null;
  }

  void _resetStack() {
    pegs = <List<int>>[
      List<int>.generate(discCount, (i) => discCount - i),
      <int>[],
      <int>[],
    ];
    selectedPeg = null;
  }

  bool get isCurrentStackSolved => pegs[2].length == discCount;

  bool canMoveDisc(int from, int to) {
    if (from == to || pegs[from].isEmpty) return false;
    if (pegs[to].isEmpty) return true;
    return pegs[from].last < pegs[to].last;
  }

  bool moveDisc(int from, int to) {
    if (!canMoveDisc(from, to)) return false;
    final disc = pegs[from].removeLast();
    pegs[to].add(disc);
    playerMoves[currentTurnPlayer]++;
    selectedPeg = null;

    if (isCurrentStackSolved) {
      playerSolved[currentTurnPlayer] = true;
    }
    return true;
  }

  void advanceToSecondPlayer() {
    currentTurnPlayer = 1;
    _resetStack();
  }

  void finalizeDuel() {
    isFinished = true;
    if (playerMoves[0] < playerMoves[1]) {
      winnerIndex = 0;
    } else if (playerMoves[1] < playerMoves[0]) {
      winnerIndex = 1;
    } else {
      winnerIndex = null; // Tie
    }
  }

  /// Generates recursive optimal Hanoi moves and injects controlled detours for Easy/Hard.
  List<math.Point<int>> generateBotSolveSequence(
    BotDifficulty difficulty, [
    math.Random? rng,
  ]) {
    final random = rng ?? math.Random();
    final optimal = <math.Point<int>>[];

    void hanoi(int n, int from, int to, int aux) {
      if (n == 0) return;
      hanoi(n - 1, from, aux, to);
      optimal.add(math.Point<int>(from, to));
      hanoi(n - 1, aux, to, from);
    }

    hanoi(discCount, 0, 2, 1);
    if (difficulty == BotDifficulty.superHard) {
      return optimal;
    }

    // Add realistic reversible detour pairs so bot remains legal and finishes cleanly
    final result = <math.Point<int>>[];
    final sim = List<List<int>>.generate(
      3,
      (i) => i == 0 ? List<int>.generate(discCount, (k) => discCount - k) : <int>[],
    );
    final detourRate = difficulty == BotDifficulty.easy ? 0.28 : 0.10;

    for (final step in optimal) {
      if (random.nextDouble() < detourRate) {
        // Find any legal detour move and immediately undo it
        final detours = <math.Point<int>>[];
        for (int f = 0; f < 3; f++) {
          for (int t = 0; t < 3; t++) {
            if (f == t || sim[f].isEmpty) continue;
            if (sim[t].isEmpty || sim[f].last < sim[t].last) {
              if (f != step.x || t != step.y) detours.add(math.Point<int>(f, t));
            }
          }
        }
        if (detours.isNotEmpty) {
          final d = detours[random.nextInt(detours.length)];
          result.add(d);
          result.add(math.Point<int>(d.y, d.x));
        }
      }
      final disc = sim[step.x].removeLast();
      sim[step.y].add(disc);
      result.add(step);
    }
    return result;
  }
}

class TowerOfHanoiScreen extends StatefulWidget {
  const TowerOfHanoiScreen({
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
  State<TowerOfHanoiScreen> createState() => _TowerOfHanoiScreenState();
}

class _TowerOfHanoiScreenState extends State<TowerOfHanoiScreen> {
  late TowerOfHanoiEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showCurtain = false;
  bool _botAnimating = false;
  List<math.Point<int>> _botQueue = <math.Point<int>>[];
  int _botQueueIdx = 0;

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.towerOfHanoi);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = TowerOfHanoiEngine(
      discCount: 4,
      vsBot: cfg?.vsBot ?? snap?.vsBot ?? false,
    );
    _sessionId = 'hanoi_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.towerOfHanoi);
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
    super.dispose();
  }

  void _onTapPeg(int pegIndex) {
    if (_engine.isFinished || _botAnimating || _showCurtain) return;
    if (_engine.vsBot && _engine.currentTurnPlayer == 1) return;

    final selected = _engine.selectedPeg;
    if (selected == null) {
      if (_engine.pegs[pegIndex].isEmpty) return;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _engine.selectedPeg = pegIndex);
      return;
    }

    if (selected == pegIndex) {
      setState(() => _engine.selectedPeg = null);
      return;
    }

    if (!_engine.moveDisc(selected, pegIndex)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() => _engine.selectedPeg = null);
      return;
    }

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {});

    if (_engine.isCurrentStackSolved) {
      _onCurrentPlayerSolved();
    }
  }

  Future<void> _onCurrentPlayerSolved() async {
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    if (_engine.currentTurnPlayer == 0) {
      if (_engine.vsBot) {
        _engine.advanceToSecondPlayer();
        _botQueue = _engine.generateBotSolveSequence(_difficulty);
        _botQueueIdx = 0;
        setState(() => _botAnimating = true);
        _scheduleNextBotStep();
      } else {
        setState(() {
          _engine.advanceToSecondPlayer();
          _showCurtain = true;
        });
      }
      return;
    }

    _engine.finalizeDuel();
    await _finishMatch();
  }

  void _scheduleNextBotStep() {
    _botTimer?.cancel();
    _botTimer = Timer(const Duration(milliseconds: 170), () {
      if (!mounted || !_botAnimating) return;
      if (_botQueueIdx >= _botQueue.length) {
        _finishBotSolve();
        return;
      }
      final step = _botQueue[_botQueueIdx++];
      setState(() {
        _engine.moveDisc(step.x, step.y);
      });
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      if (_engine.isCurrentStackSolved) {
        _finishBotSolve();
      } else {
        _scheduleNextBotStep();
      }
    });
  }

  void _skipBotAnimation() {
    _botTimer?.cancel();
    while (_botQueueIdx < _botQueue.length && !_engine.isCurrentStackSolved) {
      final step = _botQueue[_botQueueIdx++];
      _engine.moveDisc(step.x, step.y);
    }
    _finishBotSolve();
  }

  Future<void> _finishBotSolve() async {
    _botAnimating = false;
    _engine.finalizeDuel();
    setState(() => _showVictoryOverlay = true);
    await _finishMatch();
  }

  Future<void> _finishMatch() async {
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex == 1 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.towerOfHanoi,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _engine.totalMoves,
      scores: List<int>.from(_engine.playerMoves),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (mounted) setState(() => _isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot, int? nextDiscCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(
        nextDiscCount: nextDiscCount ?? _engine.discCount,
        nextVsBot: nextVsBot,
      );
      _sessionId = 'hanoi_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showCurtain = false;
      _botAnimating = false;
      _botQueue = <math.Point<int>>[];
      _botQueueIdx = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.towerOfHanoi);
    final activeColor = ArcadeColors.playerColor(_engine.currentTurnPlayer);
    final p1Name = _strategyPlayerName(
      1,
      vsBot: _engine.vsBot,
      playerNames: _playerNames,
    );

    final status = _engine.isFinished
        ? null
        : _botAnimating
            ? 'Bot (${_difficulty.label}) executing recursive Hanoi solve...'
            : _engine.currentTurnPlayer == 0
                ? 'Move stack to Peg 3 · Optimal par: ${_engine.optimalMoves} moves'
                : 'Beat ${_engine.playerMoves[0]} moves! Optimal par: ${_engine.optimalMoves}';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentTurnPlayer,
      playerCount: 2,
      scores: _engine.playerMoves,
      vsBot: _engine.vsBot,
      scoreUnit: ' moves',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Exact tie at ${_engine.playerMoves[0]} moves each!'
          : '$winnerName solved ${_engine.discCount} discs in ${_engine.playerMoves[_engine.winnerIndex!]} moves (optimal ${_engine.optimalMoves})!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.totalMoves,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      extraControl: Container(
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <int>[4, 5].map((count) {
            final selected = _engine.discCount == count;
            return GestureDetector(
              onTap: () {
                if (!selected) {
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _restart(nextDiscCount: count);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? ArcadeColors.amber.withValues(alpha: 0.24)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${count}D',
                  style: TextStyle(
                    color: selected
                        ? ArcadeColors.amber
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
          if (_showCurtain) {
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: PassDeviceCurtain(
                playerName: p1Name,
                playerColor: ArcadeColors.coral,
                prompt:
                    'Player 1 finished in ${_engine.playerMoves[0]} moves. Beat that score!',
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _showCurtain = false),
              ),
            );
          }

          final maxW = constraints.maxWidth.clamp(280.0, 560.0);
          final stageH = (constraints.maxHeight - 80).clamp(180.0, 290.0);
          const discColors = <Color>[
            ArcadeColors.cyan,
            ArcadeColors.emerald,
            ArcadeColors.amber,
            ArcadeColors.coral,
            ArcadeColors.violet,
          ];

          return ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: _StrategyBoardContainer(
              accent: activeColor,
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: stageH,
                    child: Row(
                      children: List<Widget>.generate(3, (pegIdx) {
                        final stack = _engine.pegs[pegIdx];
                        final isSelected = _engine.selectedPeg == pegIdx;
                        final canDropHere = _engine.selectedPeg != null &&
                            _engine.canMoveDisc(_engine.selectedPeg!, pegIdx);

                        return Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _onTapPeg(pegIdx),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? activeColor.withValues(alpha: 0.14)
                                    : canDropHere
                                        ? ArcadeColors.emerald
                                            .withValues(alpha: 0.08)
                                        : ArcadeColors.bgSurface
                                            .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? activeColor
                                      : canDropHere
                                          ? ArcadeColors.emerald
                                              .withValues(alpha: 0.65)
                                          : ArcadeColors.borderSubtle,
                                  width: isSelected || canDropHere ? 1.6 : 1.0,
                                ),
                              ),
                              child: LayoutBuilder(
                                builder: (ctx, pegBox) {
                                  final pegW = pegBox.maxWidth;
                                  final pegH = pegBox.maxHeight;
                                  final discH =
                                      ((pegH - 36) / (_engine.discCount + 1))
                                          .clamp(16.0, 30.0);

                                  return Stack(
                                    alignment: Alignment.bottomCenter,
                                    children: <Widget>[
                                      // Vertical rod
                                      Positioned(
                                        bottom: 8,
                                        top: 12,
                                        child: Container(
                                          width: 8,
                                          decoration: BoxDecoration(
                                            color: ArcadeColors.textMuted
                                                .withValues(alpha: 0.35),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                        ),
                                      ),
                                      // Base plate
                                      Positioned(
                                        bottom: 4,
                                        left: 4,
                                        right: 4,
                                        child: Container(
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: pegIdx == 2
                                                ? ArcadeColors.emerald
                                                    .withValues(alpha: 0.5)
                                                : ArcadeColors.borderBright,
                                            borderRadius:
                                                BorderRadius.circular(3),
                                          ),
                                        ),
                                      ),
                                      // Stacked discs
                                      ...List<Widget>.generate(stack.length,
                                          (i) {
                                        final discSize = stack[i];
                                        final isTop = i == stack.length - 1;
                                        final lifted = isSelected && isTop;
                                        final wFrac = 0.34 +
                                            0.62 *
                                                (discSize / _engine.discCount);
                                        final color = discColors[
                                            (discSize - 1) % discColors.length];
                                        final bottomY = 12.0 +
                                            i * (discH + 3) +
                                            (lifted ? 18.0 : 0.0);

                                        return AnimatedPositioned(
                                          duration:
                                              const Duration(milliseconds: 170),
                                          curve: Curves.easeOutBack,
                                          bottom: bottomY,
                                          child: Container(
                                            width: (pegW * wFrac)
                                                .clamp(28.0, pegW - 4),
                                            height: discH,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: <Color>[
                                                  color.withValues(alpha: 0.95),
                                                  color.withValues(alpha: 0.65),
                                                ],
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: lifted
                                                    ? Colors.white
                                                    : Colors.white.withValues(
                                                        alpha: 0.3),
                                                width: lifted ? 1.8 : 1.0,
                                              ),
                                              boxShadow: <BoxShadow>[
                                                BoxShadow(
                                                  color: color.withValues(
                                                    alpha: lifted ? 0.55 : 0.25,
                                                  ),
                                                  blurRadius: lifted ? 12 : 5,
                                                ),
                                              ],
                                            ),
                                            child: Text(
                                              '$discSize',
                                              style: const TextStyle(
                                                color: ArcadeColors.bgDeep,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        );
                                      }),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: <Widget>[
                      const Text(
                        'PEG 1 (START)',
                        style: TextStyle(
                          color: ArcadeColors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'PEG 2',
                        style: TextStyle(
                          color: ArcadeColors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'PEG 3 (GOAL)',
                        style: TextStyle(
                          color: ArcadeColors.emerald,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (_botAnimating) ...<Widget>[
                    const SizedBox(height: 8),
                    ArcadeButton(
                      label: 'INSTANT FINISH BOT',
                      icon: Icons.fast_forward_rounded,
                      color: ArcadeColors.amber,
                      compact: true,
                      onPressed: _skipBotAnimation,
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 7. PEG SOLITAIRE (GameId.pegSolitaire)
// ============================================================================

class PegJump {
  const PegJump(this.fromR, this.fromC, this.toR, this.toC);
  final int fromR;
  final int fromC;
  final int toR;
  final int toC;

  int get midR => (fromR + toR) ~/ 2;
  int get midC => (fromC + toC) ~/ 2;
}

class PegSolitaireEngine {
  PegSolitaireEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 7;
  static const List<List<int>> _dirs = <List<int>>[
    <int>[-1, 0],
    <int>[1, 0],
    <int>[0, -1],
    <int>[0, 1],
  ];

  bool vsBot;
  late List<List<int>> board; // -1 = invalid corner, 0 = empty, 1 = peg
  int currentTurnPlayer = 0;
  late List<int> remainingPegsByPlayer;
  late List<int> movesByPlayer;
  math.Point<int>? selectedPeg;
  bool isFinished = false;
  int? winnerIndex;

  static bool isValidHole(int r, int c) {
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    final top = r < 2;
    final bottom = r > 4;
    final left = c < 2;
    final right = c > 4;
    return !((top && left) || (top && right) || (bottom && left) || (bottom && right));
  }

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    _resetBoard();
    currentTurnPlayer = 0;
    remainingPegsByPlayer = <int>[32, 32];
    movesByPlayer = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
  }

  void _resetBoard() {
    board = List<List<int>>.generate(size, (r) {
      return List<int>.generate(size, (c) {
        if (!isValidHole(r, c)) return -1;
        if (r == 3 && c == 3) return 0;
        return 1;
      });
    });
    selectedPeg = null;
  }

  int get currentPegCount {
    int count = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (board[r][c] == 1) count++;
      }
    }
    return count;
  }

  int get totalMoves => movesByPlayer[0] + movesByPlayer[1];

  List<PegJump> legalJumps([List<List<int>>? targetBoard]) {
    final b = targetBoard ?? board;
    final jumps = <PegJump>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] != 1) continue;
        for (final d in _dirs) {
          final mr = r + d[0];
          final mc = c + d[1];
          final tr = r + d[0] * 2;
          final tc = c + d[1] * 2;
          if (tr < 0 || tr >= size || tc < 0 || tc >= size) continue;
          if (b[mr][mc] == 1 && b[tr][tc] == 0) {
            jumps.add(PegJump(r, c, tr, tc));
          }
        }
      }
    }
    return jumps;
  }

  List<PegJump> jumpsFrom(int r, int c) {
    return legalJumps().where((j) => j.fromR == r && j.fromC == c).toList();
  }

  bool get isCurrentTurnComplete => legalJumps().isEmpty;

  bool applyJump(PegJump jump) {
    if (board[jump.fromR][jump.fromC] != 1 ||
        board[jump.midR][jump.midC] != 1 ||
        board[jump.toR][jump.toC] != 0) {
      return false;
    }
    board[jump.fromR][jump.fromC] = 0;
    board[jump.midR][jump.midC] = 0;
    board[jump.toR][jump.toC] = 1;
    selectedPeg = null;
    movesByPlayer[currentTurnPlayer]++;
    remainingPegsByPlayer[currentTurnPlayer] = currentPegCount;
    return true;
  }

  void advanceToSecondPlayer() {
    currentTurnPlayer = 1;
    _resetBoard();
  }

  void finalizeDuel() {
    isFinished = true;
    final p0 = remainingPegsByPlayer[0];
    final p1 = remainingPegsByPlayer[1];
    if (p0 < p1) {
      winnerIndex = 0;
    } else if (p1 < p0) {
      winnerIndex = 1;
    } else {
      winnerIndex = null;
    }
  }

  double _evaluateBoard(List<List<int>> b) {
    int pegs = 0;
    int isolated = 0;
    int cornerPegs = 0;
    double centerDist = 0;

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] != 1) continue;
        pegs++;
        final dist = (r - 3).abs() + (c - 3).abs();
        centerDist += dist;
        if ((r == 0 || r == 6) && (c == 2 || c == 4) ||
            (c == 0 || c == 6) && (r == 2 || r == 4)) {
          cornerPegs++;
        }
        bool hasNeighbor = false;
        for (final d in _dirs) {
          final nr = r + d[0];
          final nc = c + d[1];
          if (nr >= 0 && nr < size && nc >= 0 && nc < size && b[nr][nc] == 1) {
            hasNeighbor = true;
            break;
          }
        }
        if (!hasNeighbor) isolated++;
      }
    }

    final mobility = legalJumps(b).length;
    return -pegs * 25.0 +
        mobility * 4.2 -
        isolated * 11.0 -
        cornerPegs * 4.5 -
        centerDist * 0.65;
  }

  List<List<int>> _cloneWithJump(List<List<int>> b, PegJump j) {
    final copy = <List<int>>[for (final row in b) List<int>.from(row)];
    copy[j.fromR][j.fromC] = 0;
    copy[j.midR][j.midC] = 0;
    copy[j.toR][j.toC] = 1;
    return copy;
  }

  double _lookaheadScore(List<List<int>> b, int depth) {
    final moves = legalJumps(b);
    if (depth == 0 || moves.isEmpty) {
      final pegs = b.expand((r) => r).where((v) => v == 1).length;
      if (moves.isEmpty && pegs == 1 && b[3][3] == 1) return 10000.0;
      if (moves.isEmpty) return 2000.0 - pegs * 120.0;
      return _evaluateBoard(b);
    }

    // Beam top 5 moves by immediate evaluation to keep search instant
    final scored = <({PegJump j, List<List<int>> next, double s})>[];
    for (final m in moves) {
      final nb = _cloneWithJump(b, m);
      scored.add((j: m, next: nb, s: _evaluateBoard(nb)));
    }
    scored.sort((a, b) => b.s.compareTo(a.s));

    double best = -1e9;
    for (final entry in scored.take(math.min(5, scored.length))) {
      final val = _lookaheadScore(entry.next, depth - 1);
      if (val > best) best = val;
    }
    return best;
  }

  PegJump? chooseBotJump(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final jumps = legalJumps();
    if (jumps.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      return jumps[random.nextInt(jumps.length)];
    }

    final depth = difficulty == BotDifficulty.hard ? 1 : 3;
    double bestScore = -1e9;
    PegJump bestJump = jumps.first;

    for (final j in jumps) {
      final nb = _cloneWithJump(board, j);
      final s = _lookaheadScore(nb, depth) +
          (difficulty == BotDifficulty.hard ? random.nextDouble() * 3.5 : 0.0);
      if (s > bestScore) {
        bestScore = s;
        bestJump = j;
      }
    }
    return bestJump;
  }
}

class PegSolitaireScreen extends StatefulWidget {
  const PegSolitaireScreen({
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
  State<PegSolitaireScreen> createState() => _PegSolitaireScreenState();
}

class _PegSolitaireScreenState extends State<PegSolitaireScreen> {
  late PegSolitaireEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showCurtain = false;
  bool _botAnimating = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.pegSolitaire);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = PegSolitaireEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'peg_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.pegSolitaire);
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
    super.dispose();
  }

  void _onTapHole(int r, int c) {
    if (_engine.isFinished || _showCurtain || _botAnimating) return;
    if (_engine.vsBot && _engine.currentTurnPlayer == 1) return;
    if (!PegSolitaireEngine.isValidHole(r, c)) return;

    final selected = _engine.selectedPeg;
    if (selected != null) {
      final matching = _engine
          .jumpsFrom(selected.x, selected.y)
          .where((j) => j.toR == r && j.toC == c)
          .toList();
      if (matching.isNotEmpty) {
        _executeJump(matching.first);
        return;
      }
    }

    if (_engine.board[r][c] == 1) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _engine.selectedPeg = math.Point<int>(r, c));
    } else {
      setState(() => _engine.selectedPeg = null);
    }
  }

  void _executeJump(PegJump jump) {
    if (!_engine.applyJump(jump)) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    setState(() {});

    if (_engine.isCurrentTurnComplete) {
      _onTurnEnded();
    }
  }

  Future<void> _onTurnEnded() async {
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    if (_engine.currentTurnPlayer == 0) {
      if (_engine.vsBot) {
        _engine.advanceToSecondPlayer();
        setState(() => _botAnimating = true);
        _scheduleNextBotJump();
      } else {
        setState(() {
          _engine.advanceToSecondPlayer();
          _showCurtain = true;
        });
      }
      return;
    }

    _engine.finalizeDuel();
    await _finishMatch();
  }

  void _scheduleNextBotJump() {
    _botTimer?.cancel();
    _botTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || !_botAnimating) return;
      final jump = _engine.chooseBotJump(_difficulty);
      if (jump == null) {
        _finishBotRun();
        return;
      }
      setState(() {
        _engine.applyJump(jump);
      });
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      if (_engine.isCurrentTurnComplete) {
        _finishBotRun();
      } else {
        _scheduleNextBotJump();
      }
    });
  }

  void _skipBotRun() {
    _botTimer?.cancel();
    while (!_engine.isCurrentTurnComplete) {
      final jump = _engine.chooseBotJump(_difficulty);
      if (jump == null) break;
      _engine.applyJump(jump);
    }
    _finishBotRun();
  }

  Future<void> _finishBotRun() async {
    _botAnimating = false;
    _engine.finalizeDuel();
    await _finishMatch();
  }

  Future<void> _finishMatch() async {
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex == 1 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.pegSolitaire,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _engine.totalMoves,
      scores: List<int>.from(_engine.remainingPegsByPlayer),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (mounted) setState(() => _isNewHighScore = isNew);
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'peg_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showCurtain = false;
      _botAnimating = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pegSolitaire);
    final activeColor = ArcadeColors.playerColor(_engine.currentTurnPlayer);
    final p1Name = _strategyPlayerName(
      1,
      vsBot: _engine.vsBot,
      playerNames: _playerNames,
    );

    final status = _engine.isFinished
        ? null
        : _botAnimating
            ? 'Bot (${_difficulty.label}) running lookahead peg jumps...'
            : _engine.selectedPeg != null
                ? 'Tap a glowing green hole to jump & remove peg'
                : '${_engine.currentPegCount} pegs left · Jump orthogonally over pegs';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentTurnPlayer,
      playerCount: 2,
      scores: _engine.remainingPegsByPlayer,
      vsBot: _engine.vsBot,
      scoreUnit: ' left',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Both finished with ${_engine.remainingPegsByPlayer[0]} pegs left — Draw!'
          : '$winnerName won leaving only ${_engine.remainingPegsByPlayer[_engine.winnerIndex!]} peg(s)!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.totalMoves,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          if (_showCurtain) {
            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: PassDeviceCurtain(
                playerName: p1Name,
                playerColor: ArcadeColors.coral,
                prompt:
                    'Player 1 left ${_engine.remainingPegsByPlayer[0]} pegs. Leave fewer to win!',
                hapticsEnabled: widget.cache.hapticsEnabled,
                onReveal: () => setState(() => _showCurtain = false),
              ),
            );
          }

          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 54)
              .clamp(220.0, 380.0);
          final jumpTargets = _engine.selectedPeg != null
              ? _engine
                  .jumpsFrom(_engine.selectedPeg!.x, _engine.selectedPeg!.y)
                  .map((j) => math.Point<int>(j.toR, j.toC))
                  .toSet()
              : const <math.Point<int>>{};

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _StrategyBoardContainer(
                  accent: activeColor,
                  padding: const EdgeInsets.all(10),
                  child: SizedBox(
                    width: side,
                    height: side,
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: PegSolitaireEngine.size,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                      ),
                      itemCount: PegSolitaireEngine.size * PegSolitaireEngine.size,
                      itemBuilder: (context, idx) {
                        final r = idx ~/ PegSolitaireEngine.size;
                        final c = idx % PegSolitaireEngine.size;
                        final cell = _engine.board[r][c];
                        if (cell == -1) return const SizedBox.shrink();

                        final pt = math.Point<int>(r, c);
                        final isSelected = _engine.selectedPeg == pt;
                        final isTarget = jumpTargets.contains(pt);
                        final hasPeg = cell == 1;

                        return GestureDetector(
                          onTap: () => _onTapHole(r, c),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isTarget
                                  ? ArcadeColors.emerald.withValues(alpha: 0.25)
                                  : ArcadeColors.bgSurface,
                              border: Border.all(
                                color: isTarget
                                    ? ArcadeColors.emerald
                                    : isSelected
                                        ? Colors.white
                                        : ArcadeColors.borderSubtle,
                                width: isTarget || isSelected ? 1.8 : 1.0,
                              ),
                            ),
                            child: Center(
                              child: hasPeg
                                  ? AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 140),
                                      width: isSelected ? 22 : 18,
                                      height: isSelected ? 22 : 18,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: RadialGradient(
                                          center: const Alignment(-0.3, -0.3),
                                          colors: <Color>[
                                            Colors.white.withValues(alpha: 0.8),
                                            isSelected
                                                ? ArcadeColors.amber
                                                : activeColor,
                                            (isSelected
                                                    ? ArcadeColors.amber
                                                    : activeColor)
                                                .withValues(alpha: 0.6),
                                          ],
                                        ),
                                        boxShadow: <BoxShadow>[
                                          BoxShadow(
                                            color: (isSelected
                                                    ? ArcadeColors.amber
                                                    : activeColor)
                                                .withValues(
                                              alpha: isSelected ? 0.65 : 0.3,
                                            ),
                                            blurRadius: isSelected ? 10 : 4,
                                          ),
                                        ],
                                      ),
                                    )
                                  : isTarget
                                      ? Container(
                                          width: 10,
                                          height: 10,
                                          decoration: const BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: ArcadeColors.emerald,
                                          ),
                                        )
                                      : Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: ArcadeColors.textMuted
                                                .withValues(alpha: 0.4),
                                          ),
                                        ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (_botAnimating) ...<Widget>[
                  const SizedBox(height: 8),
                  ArcadeButton(
                    label: 'INSTANT FINISH BOT',
                    icon: Icons.fast_forward_rounded,
                    color: ArcadeColors.amber,
                    compact: true,
                    onPressed: _skipBotRun,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 8. DOMINEERING (GameId.domineering)
// ============================================================================

class _DomineeringSnapshot {
  const _DomineeringSnapshot({
    required this.grid,
    required this.currentPlayer,
    required this.moveCount,
    required this.dominoCounts,
  });

  final List<List<int>> grid;
  final int currentPlayer;
  final int moveCount;
  final List<int> dominoCounts;
}

class DomineeringEngine {
  DomineeringEngine({this.vsBot = false})
      : grid = List<List<int>>.generate(
          size,
          (_) => List<int>.filled(size, -1),
        ),
        dominoCounts = <int>[0, 0];

  static const int size = 6;

  bool vsBot;
  List<List<int>> grid; // -1 empty, 0 = P0 (vertical), 1 = P1 (horizontal)
  int currentPlayer = 0; // P0 = 2x1 vertical, P1 = 1x2 horizontal
  int moveCount = 0;
  List<int> dominoCounts;
  bool isFinished = false;
  int? winnerIndex;
  final List<_DomineeringSnapshot> _undoStack = <_DomineeringSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    grid = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, -1),
    );
    currentPlayer = 0;
    moveCount = 0;
    dominoCounts = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
    _undoStack.clear();
  }

  List<math.Point<int>> legalAnchors(int player, [List<List<int>>? board]) {
    final b = board ?? grid;
    final anchors = <math.Point<int>>[];
    if (player == 0) {
      // 2x1 vertical: (r, c) and (r+1, c)
      for (int r = 0; r < size - 1; r++) {
        for (int c = 0; c < size; c++) {
          if (b[r][c] == -1 && b[r + 1][c] == -1) {
            anchors.add(math.Point<int>(r, c));
          }
        }
      }
    } else {
      // 1x2 horizontal: (r, c) and (r, c+1)
      for (int r = 0; r < size; r++) {
        for (int c = 0; c < size - 1; c++) {
          if (b[r][c] == -1 && b[r][c + 1] == -1) {
            anchors.add(math.Point<int>(r, c));
          }
        }
      }
    }
    return anchors;
  }

  bool place(int r, int c) {
    if (isFinished) return false;
    if (!_isLegalAnchor(currentPlayer, r, c)) return false;

    _undoStack.add(
      _DomineeringSnapshot(
        grid: <List<int>>[for (final row in grid) List<int>.from(row)],
        currentPlayer: currentPlayer,
        moveCount: moveCount,
        dominoCounts: List<int>.from(dominoCounts),
      ),
    );

    if (currentPlayer == 0) {
      grid[r][c] = 0;
      grid[r + 1][c] = 0;
    } else {
      grid[r][c] = 1;
      grid[r][c + 1] = 1;
    }
    dominoCounts[currentPlayer]++;
    moveCount++;

    final nextPlayer = 1 - currentPlayer;
    if (legalAnchors(nextPlayer).isEmpty) {
      isFinished = true;
      winnerIndex = currentPlayer;
    } else {
      currentPlayer = nextPlayer;
    }
    return true;
  }

  bool _isLegalAnchor(int player, int r, int c) {
    if (player == 0) {
      return r >= 0 &&
          r < size - 1 &&
          c >= 0 &&
          c < size &&
          grid[r][c] == -1 &&
          grid[r + 1][c] == -1;
    } else {
      return r >= 0 &&
          r < size &&
          c >= 0 &&
          c < size - 1 &&
          grid[r][c] == -1 &&
          grid[r][c + 1] == -1;
    }
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    grid = snap.grid;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    dominoCounts = snap.dominoCounts;
    isFinished = false;
    winnerIndex = null;
    return true;
  }

  int _evaluateMobilityParity(List<List<int>> b) {
    int p1Horiz = 0;
    int p0Vert = 0;
    int p1Safe = 0; // Horizontal slots isolated vertically
    int p0Safe = 0; // Vertical slots isolated horizontally

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (b[r][c] != -1) continue;
        if (c + 1 < size && b[r][c + 1] == -1) {
          p1Horiz++;
          final leftVertBlocked = (r == 0 || b[r - 1][c] != -1) &&
              (r == size - 1 || b[r + 1][c] != -1);
          final rightVertBlocked = (r == 0 || b[r - 1][c + 1] != -1) &&
              (r == size - 1 || b[r + 1][c + 1] != -1);
          if (leftVertBlocked && rightVertBlocked) p1Safe++;
        }
        if (r + 1 < size && b[r + 1][c] == -1) {
          p0Vert++;
          final topHorizBlocked = (c == 0 || b[r][c - 1] != -1) &&
              (c == size - 1 || b[r][c + 1] != -1);
          final botHorizBlocked = (c == 0 || b[r + 1][c - 1] != -1) &&
              (c == size - 1 || b[r + 1][c + 1] != -1);
          if (topHorizBlocked && botHorizBlocked) p0Safe++;
        }
      }
    }
    return (p1Horiz - p0Vert) * 10 + (p1Safe - p0Safe) * 18;
  }

  int _alphaBeta(
    List<List<int>> b,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    final moves = legalAnchors(player, b);
    if (moves.isEmpty) {
      return player == 1 ? -10000 - depth : 10000 + depth;
    }
    if (depth == 0) {
      return _evaluateMobilityParity(b);
    }

    if (player == 1) {
      int value = -999999;
      for (final m in moves) {
        b[m.x][m.y] = 1;
        b[m.x][m.y + 1] = 1;
        value = math.max(value, _alphaBeta(b, 0, depth - 1, alpha, beta));
        b[m.x][m.y] = -1;
        b[m.x][m.y + 1] = -1;
        alpha = math.max(alpha, value);
        if (alpha >= beta) break;
      }
      return value;
    } else {
      int value = 999999;
      for (final m in moves) {
        b[m.x][m.y] = 0;
        b[m.x + 1][m.y] = 0;
        value = math.min(value, _alphaBeta(b, 1, depth - 1, alpha, beta));
        b[m.x][m.y] = -1;
        b[m.x + 1][m.y] = -1;
        beta = math.min(beta, value);
        if (alpha >= beta) break;
      }
      return value;
    }
  }

  math.Point<int>? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final moves = legalAnchors(1);
    if (moves.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      return moves[random.nextInt(moves.length)];
    }

    final b = <List<int>>[for (final row in grid) List<int>.from(row)];
    final depth = difficulty == BotDifficulty.hard
        ? 1
        : (moves.length > 18 ? 3 : 4);

    int bestScore = -999999;
    math.Point<int> bestMove = moves.first;

    for (final m in moves) {
      b[m.x][m.y] = 1;
      b[m.x][m.y + 1] = 1;
      final score = _alphaBeta(b, 0, depth, -999999, 999999) +
          (difficulty == BotDifficulty.hard ? random.nextInt(12) : 0);
      b[m.x][m.y] = -1;
      b[m.x][m.y + 1] = -1;
      if (score > bestScore) {
        bestScore = score;
        bestMove = m;
      }
    }
    return bestMove;
  }
}

class DomineeringScreen extends StatefulWidget {
  const DomineeringScreen({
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
  State<DomineeringScreen> createState() => _DomineeringScreenState();
}

class _DomineeringScreenState extends State<DomineeringScreen> {
  late DomineeringEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.domineering);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = DomineeringEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'dom_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.domineering);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 430), () {
        if (!mounted || _engine.isFinished) return;
        final m = _engine.chooseBotMove(_difficulty);
        if (m != null) {
          _placeDomino(m.x, m.y, fromBot: true);
        }
      });
    }
  }

  void _onTapCell(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    // Allow tapping anchor OR second half if anchor itself isn't legal
    if (_engine._isLegalAnchor(_engine.currentPlayer, r, c)) {
      _placeDomino(r, c);
      return;
    }
    if (_engine.currentPlayer == 0 &&
        _engine._isLegalAnchor(0, r - 1, c)) {
      _placeDomino(r - 1, c);
      return;
    }
    if (_engine.currentPlayer == 1 &&
        _engine._isLegalAnchor(1, r, c - 1)) {
      _placeDomino(r, c - 1);
      return;
    }
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
  }

  Future<void> _placeDomino(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.place(r, c)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.domineering,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.dominoCounts),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) _engine.undo();
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {});
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'dom_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.domineering);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;
    final legalMoves = _engine.legalAnchors(_engine.currentPlayer).toSet();

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is calculating mobility & parity...'
            : _engine.currentPlayer == 0
                ? 'Cyan: Place 2×1 VERTICAL domino · ${legalMoves.length} spots'
                : 'Coral: Place 1×2 HORIZONTAL domino · ${legalMoves.length} spots';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.dominoCounts,
      vsBot: _engine.vsBot,
      scoreUnit: ' tiles',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '$winnerName made the final legal domino placement and blocked the board!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 44)
              .clamp(220.0, 390.0);

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    _engine.currentPlayer == 0
                        ? Icons.view_column_rounded
                        : Icons.view_agenda_rounded,
                    size: 16,
                    color: activeColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _engine.currentPlayer == 0
                        ? 'Vertical 2×1'
                        : 'Horizontal 1×2',
                    style: TextStyle(
                      color: activeColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _StrategyBoardContainer(
                accent: activeColor,
                padding: const EdgeInsets.all(10),
                child: SizedBox(
                  width: side,
                  height: side,
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: DomineeringEngine.size,
                      mainAxisSpacing: 5,
                      crossAxisSpacing: 5,
                    ),
                    itemCount: DomineeringEngine.size * DomineeringEngine.size,
                    itemBuilder: (context, idx) {
                      final r = idx ~/ DomineeringEngine.size;
                      final c = idx % DomineeringEngine.size;
                      final owner = _engine.grid[r][c];
                      final isAnchor = !isBotTurn &&
                          !_engine.isFinished &&
                          legalMoves.contains(math.Point<int>(r, c));

                      final cellColor = owner != -1
                          ? ArcadeColors.playerColor(owner)
                          : isAnchor
                              ? activeColor.withValues(alpha: 0.16)
                              : ArcadeColors.bgSurface;

                      return GestureDetector(
                        onTap: () => _onTapCell(r, c),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          decoration: BoxDecoration(
                            color: owner != -1
                                ? cellColor.withValues(alpha: 0.85)
                                : cellColor,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: owner != -1
                                  ? Colors.white.withValues(alpha: 0.35)
                                  : isAnchor
                                      ? activeColor.withValues(alpha: 0.65)
                                      : ArcadeColors.borderSubtle,
                              width: isAnchor ? 1.4 : 1.0,
                            ),
                          ),
                          child: owner != -1
                              ? Center(
                                  child: Icon(
                                    owner == 0
                                        ? Icons.more_vert_rounded
                                        : Icons.more_horiz_rounded,
                                    size: 16,
                                    color: ArcadeColors.bgDeep,
                                  ),
                                )
                              : isAnchor
                                  ? Center(
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color:
                                              activeColor.withValues(alpha: 0.8),
                                        ),
                                      ),
                                    )
                                  : null,
                        ),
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

// ============================================================================
// 9. CHOMP (GameId.chomp)
// ============================================================================

class ChompEngine {
  ChompEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int rows = 5;
  static const int cols = 7;

  bool vsBot;
  late List<int> rowLengths; // Non-increasing row lengths: cols >= r0 >= r1 >= ... >= r4 >= 0
  int currentPlayer = 0;
  int moveCount = 0;
  late List<int> tilesEaten;
  bool isFinished = false;
  int? winnerIndex;

  final Map<String, bool> _winningCache = <String, bool>{};

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    rowLengths = List<int>.filled(rows, cols);
    currentPlayer = 0;
    moveCount = 0;
    tilesEaten = <int>[0, 0];
    isFinished = false;
    winnerIndex = null;
  }

  bool isTileAlive(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    return c < rowLengths[r];
  }

  int get remainingTiles => rowLengths.fold<int>(0, (s, v) => s + v);

  int previewBiteCount(int r, int c) {
    if (!isTileAlive(r, c)) return 0;
    int eaten = 0;
    for (int i = r; i < rows; i++) {
      if (rowLengths[i] > c) {
        eaten += rowLengths[i] - c;
      }
    }
    return eaten;
  }

  bool bite(int r, int c) {
    if (isFinished || !isTileAlive(r, c)) return false;

    final eaten = previewBiteCount(r, c);
    for (int i = r; i < rows; i++) {
      if (rowLengths[i] > c) rowLengths[i] = c;
    }
    tilesEaten[currentPlayer] += eaten;
    moveCount++;

    if (r == 0 && c == 0) {
      // Ate the poison skull tile -> loses!
      isFinished = true;
      winnerIndex = 1 - currentPlayer;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  String _stateKey(List<int> lens) => lens.join(',');

  List<int> _applyBiteToLengths(List<int> lens, int r, int c) {
    final next = List<int>.from(lens);
    for (int i = r; i < rows; i++) {
      if (next[i] > c) next[i] = c;
    }
    return next;
  }

  /// Exact retrograde DP solver across all 792 5x7 Chomp states.
  bool _isWinningState(List<int> lens) {
    // Only poison (0,0) left => next mover is forced to eat poison => losing state
    if (lens[0] == 1 && lens[1] == 0) return false;
    final key = _stateKey(lens);
    final cached = _winningCache[key];
    if (cached != null) return cached;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < lens[r]; c++) {
        if (r == 0 && c == 0) continue; // Don't willingly eat poison
        final next = _applyBiteToLengths(lens, r, c);
        if (!_isWinningState(next)) {
          _winningCache[key] = true;
          return true;
        }
      }
    }
    _winningCache[key] = false;
    return false;
  }

  math.Point<int>? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final safeMoves = <math.Point<int>>[
      for (int r = 0; r < rows; r++)
        for (int c = 0; c < rowLengths[r]; c++)
          if (!(r == 0 && c == 0)) math.Point<int>(r, c),
    ];
    if (safeMoves.isEmpty) {
      return isTileAlive(0, 0) ? const math.Point<int>(0, 0) : null;
    }

    if (difficulty == BotDifficulty.easy) {
      return safeMoves[random.nextInt(safeMoves.length)];
    }

    // Immediate winning moves (leave only (0,0))
    for (final m in safeMoves) {
      final next = _applyBiteToLengths(rowLengths, m.x, m.y);
      if (next[0] == 1 && next[1] == 0) return m;
    }

    if (difficulty == BotDifficulty.hard && random.nextDouble() < 0.45) {
      return safeMoves[random.nextInt(safeMoves.length)];
    }

    // Exact winning-state search
    final winningMoves = <math.Point<int>>[];
    for (final m in safeMoves) {
      final next = _applyBiteToLengths(rowLengths, m.x, m.y);
      if (!_isWinningState(next)) {
        winningMoves.add(m);
      }
    }
    if (winningMoves.isNotEmpty) {
      return winningMoves[random.nextInt(winningMoves.length)];
    }

    // Losing position: pick move leaving the most squares to complicate human play
    math.Point<int> best = safeMoves.first;
    int minEaten = 999;
    for (final m in safeMoves) {
      final eaten = previewBiteCount(m.x, m.y);
      if (eaten < minEaten) {
        minEaten = eaten;
        best = m;
      }
    }
    return best;
  }
}

class ChompScreen extends StatefulWidget {
  const ChompScreen({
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
  State<ChompScreen> createState() => _ChompScreenState();
}

class _ChompScreenState extends State<ChompScreen> {
  late ChompEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _armedPoisonConfirm = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty =
        cfg?.difficulty ?? snap?.difficulty ?? widget.cache.difficultyFor(GameId.chomp);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = ChompEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'chomp_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.chomp);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 460), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(_difficulty);
        if (move != null) {
          _biteTile(move.x, move.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _biteTile(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished || !_engine.isTileAlive(r, c)) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    // Guard accidental tap on skull when safe squares remain
    if (!fromBot && r == 0 && c == 0 && _engine.remainingTiles > 1) {
      if (!_armedPoisonConfirm) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        setState(() => _armedPoisonConfirm = true);
        return;
      }
    }

    if (!_engine.bite(r, c)) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.isFinished ? ArcadeSfx.capture : ArcadeSfx.tap,
    );

    setState(() {
      _armedPoisonConfirm = false;
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.chomp,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.tilesEaten),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'chomp_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _armedPoisonConfirm = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.chomp);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is searching winning Chomp states...'
            : _armedPoisonConfirm
                ? 'Warning: Tap skull again to eat poison & lose, or pick a safe tile!'
                : 'Tap any tile to bite it + all tiles below & right · Avoid (0,0)!';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.tilesEaten,
      vsBot: _engine.vsBot,
      scoreUnit: ' eaten',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: '$winnerName forced the opponent to eat the poison square!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.clamp(260.0, 480.0);
          final cellSize = math
              .min(
                (maxW - 44) / ChompEngine.cols,
                (constraints.maxHeight - 80) / ChompEngine.rows,
              )
              .clamp(28.0, 56.0);
          final gridW = cellSize * ChompEngine.cols + (ChompEngine.cols - 1) * 5;
          final gridH = cellSize * ChompEngine.rows + (ChompEngine.rows - 1) * 5;

          return _StrategyBoardContainer(
            accent: activeColor,
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: ArcadeColors.coral,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${_engine.remainingTiles} squares left · Poison at top-left',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: gridW,
                  height: gridH,
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: ChompEngine.cols,
                      mainAxisSpacing: 5,
                      crossAxisSpacing: 5,
                    ),
                    itemCount: ChompEngine.rows * ChompEngine.cols,
                    itemBuilder: (context, idx) {
                      final r = idx ~/ ChompEngine.cols;
                      final c = idx % ChompEngine.cols;
                      final alive = _engine.isTileAlive(r, c);
                      final isPoison = r == 0 && c == 0;

                      if (!alive) {
                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.025),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.05),
                            ),
                          ),
                        );
                      }

                      return GestureDetector(
                        onTap: () => _biteTile(r, c),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: isPoison
                                  ? <Color>[
                                      ArcadeColors.coral,
                                      ArcadeColors.coral.withValues(alpha: 0.55),
                                    ]
                                  : <Color>[
                                      ArcadeColors.amber.withValues(alpha: 0.85),
                                      const Color(0xFF9C5B16),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isPoison
                                  ? Colors.white.withValues(alpha: 0.75)
                                  : ArcadeColors.amber.withValues(alpha: 0.6),
                              width: isPoison ? 1.8 : 1.0,
                            ),
                            boxShadow: isPoison
                                ? <BoxShadow>[
                                    BoxShadow(
                                      color: ArcadeColors.coral
                                          .withValues(alpha: 0.5),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : const <BoxShadow>[],
                          ),
                          child: Center(
                            child: isPoison
                                ? Icon(
                                    Icons.dangerous_rounded,
                                    size: cellSize * 0.52,
                                    color: Colors.white,
                                  )
                                : Container(
                                    width: cellSize * 0.42,
                                    height: cellSize * 0.42,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.28),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 10. ATAXX INFECTION (GameId.ataxx)
// ============================================================================

class AtaxxMove {
  const AtaxxMove(this.fromR, this.fromC, this.toR, this.toC);
  final int fromR;
  final int fromC;
  final int toR;
  final int toC;

  bool get isClone =>
      math.max((fromR - toR).abs(), (fromC - toC).abs()) == 1;
}

class _AtaxxSnapshot {
  const _AtaxxSnapshot({
    required this.board,
    required this.currentPlayer,
    required this.moveCount,
    required this.lastMoveCausedPass,
  });

  final List<List<int>> board;
  final int currentPlayer;
  final int moveCount;
  final bool lastMoveCausedPass;
}

class AtaxxEngine {
  AtaxxEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 7;

  bool vsBot;
  late List<List<int>> board; // -1 empty, 0 = P0, 1 = P1
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  bool lastMoveCausedPass = false;
  math.Point<int>? selectedPiece;
  math.Point<int>? lastLanding;
  final Set<math.Point<int>> lastInfected = <math.Point<int>>{};
  final List<_AtaxxSnapshot> _undoStack = <_AtaxxSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int>>.generate(
      size,
      (_) => List<int>.filled(size, -1),
    );
    board[0][0] = 0;
    board[size - 1][size - 1] = 0;
    board[0][size - 1] = 1;
    board[size - 1][0] = 1;
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastMoveCausedPass = false;
    selectedPiece = null;
    lastLanding = null;
    lastInfected.clear();
    _undoStack.clear();
  }

  List<int> pieceCounts([List<List<int>>? b]) {
    final target = b ?? board;
    int p0 = 0;
    int p1 = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (target[r][c] == 0) p0++;
        if (target[r][c] == 1) p1++;
      }
    }
    return <int>[p0, p1];
  }

  List<AtaxxMove> legalMovesFor(int player, [List<List<int>>? b]) {
    final target = b ?? board;
    final moves = <AtaxxMove>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (target[r][c] != player) continue;
        for (int dr = -2; dr <= 2; dr++) {
          for (int dc = -2; dc <= 2; dc++) {
            if (dr == 0 && dc == 0) continue;
            final nr = r + dr;
            final nc = c + dc;
            if (nr >= 0 &&
                nr < size &&
                nc >= 0 &&
                nc < size &&
                target[nr][nc] == -1) {
              moves.add(AtaxxMove(r, c, nr, nc));
            }
          }
        }
      }
    }
    return moves;
  }

  List<AtaxxMove> movesFrom(int r, int c) {
    if (board[r][c] != currentPlayer) return const <AtaxxMove>[];
    final moves = <AtaxxMove>[];
    for (int dr = -2; dr <= 2; dr++) {
      for (int dc = -2; dc <= 2; dc++) {
        if (dr == 0 && dc == 0) continue;
        final nr = r + dr;
        final nc = c + dc;
        if (nr >= 0 &&
            nr < size &&
            nc >= 0 &&
            nc < size &&
            board[nr][nc] == -1) {
          moves.add(AtaxxMove(r, c, nr, nc));
        }
      }
    }
    return moves;
  }

  bool playMove(AtaxxMove move) {
    if (isFinished) return false;
    if (board[move.fromR][move.fromC] != currentPlayer) return false;
    if (board[move.toR][move.toC] != -1) return false;
    final dist = math.max(
      (move.fromR - move.toR).abs(),
      (move.fromC - move.toC).abs(),
    );
    if (dist < 1 || dist > 2) return false;

    _undoStack.add(
      _AtaxxSnapshot(
        board: <List<int>>[for (final row in board) List<int>.from(row)],
        currentPlayer: currentPlayer,
        moveCount: moveCount,
        lastMoveCausedPass: lastMoveCausedPass,
      ),
    );

    if (!move.isClone) {
      board[move.fromR][move.fromC] = -1;
    }
    board[move.toR][move.toC] = currentPlayer;
    lastLanding = math.Point<int>(move.toR, move.toC);
    lastInfected.clear();

    final enemy = 1 - currentPlayer;
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        if (dr == 0 && dc == 0) continue;
        final nr = move.toR + dr;
        final nc = move.toC + dc;
        if (nr >= 0 &&
            nr < size &&
            nc >= 0 &&
            nc < size &&
            board[nr][nc] == enemy) {
          board[nr][nc] = currentPlayer;
          lastInfected.add(math.Point<int>(nr, nc));
        }
      }
    }

    moveCount++;
    selectedPiece = null;
    lastMoveCausedPass = false;

    final counts = pieceCounts();
    final emptyLeft = (size * size) - counts[0] - counts[1];
    if (counts[0] == 0 || counts[1] == 0 || emptyLeft == 0) {
      _finalizeByCount(counts);
      return true;
    }

    final nextMoves = legalMovesFor(enemy);
    if (nextMoves.isNotEmpty) {
      currentPlayer = enemy;
    } else if (legalMovesFor(currentPlayer).isNotEmpty) {
      lastMoveCausedPass = true;
    } else {
      _finalizeByCount(counts);
    }
    return true;
  }

  void _finalizeByCount(List<int> counts) {
    isFinished = true;
    if (counts[0] > counts[1]) {
      winnerIndex = 0;
    } else if (counts[1] > counts[0]) {
      winnerIndex = 1;
    } else {
      winnerIndex = null;
    }
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    board = snap.board;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    lastMoveCausedPass = snap.lastMoveCausedPass;
    isFinished = false;
    winnerIndex = null;
    selectedPiece = null;
    lastLanding = null;
    lastInfected.clear();
    return true;
  }

  List<List<int>> _simulateMove(List<List<int>> b, AtaxxMove m, int player) {
    final next = <List<int>>[for (final row in b) List<int>.from(row)];
    if (!m.isClone) next[m.fromR][m.fromC] = -1;
    next[m.toR][m.toC] = player;
    final enemy = 1 - player;
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        final nr = m.toR + dr;
        final nc = m.toC + dc;
        if (nr >= 0 &&
            nr < size &&
            nc >= 0 &&
            nc < size &&
            next[nr][nc] == enemy) {
          next[nr][nc] = player;
        }
      }
    }
    return next;
  }

  int _evalBoard(List<List<int>> b) {
    final counts = pieceCounts(b);
    if (counts[0] == 0) return 10000;
    if (counts[1] == 0) return -10000;
    int cornerBonus = 0;
    for (final c in const <List<int>>[
      <int>[0, 0],
      <int>[0, 6],
      <int>[6, 0],
      <int>[6, 6],
    ]) {
      if (b[c[0]][c[1]] == 1) cornerBonus += 6;
      if (b[c[0]][c[1]] == 0) cornerBonus -= 6;
    }
    return (counts[1] - counts[0]) * 20 + cornerBonus;
  }

  AtaxxMove? chooseBotMove(BotDifficulty difficulty, [math.Random? rng]) {
    final random = rng ?? math.Random();
    final moves = legalMovesFor(1);
    if (moves.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      return moves[random.nextInt(moves.length)];
    }

    // Deduplicate clone destinations so search doesn't waste effort on identical clone outcomes
    final uniqueMoves = <AtaxxMove>[];
    final seenCloneDest = <math.Point<int>>{};
    for (final m in moves) {
      if (m.isClone) {
        final dest = math.Point<int>(m.toR, m.toC);
        if (seenCloneDest.add(dest)) uniqueMoves.add(m);
      } else {
        uniqueMoves.add(m);
      }
    }

    final ranked = <({AtaxxMove m, List<List<int>> next, int score})>[];
    for (final m in uniqueMoves) {
      final nb = _simulateMove(board, m, 1);
      final s = _evalBoard(nb) + (m.isClone ? 12 : 0);
      ranked.add((m: m, next: nb, score: s));
    }
    ranked.sort((a, b) => b.score.compareTo(a.score));

    if (difficulty == BotDifficulty.hard) {
      final topPool = ranked.take(math.min(2, ranked.length)).toList();
      return topPool[random.nextInt(topPool.length)].m;
    }

    // Super Hard: 2-ply lookahead over top 12 moves
    int bestVal = -999999;
    AtaxxMove bestMove = ranked.first.m;

    for (final entry in ranked.take(math.min(12, ranked.length))) {
      final humanMoves = legalMovesFor(0, entry.next);
      if (humanMoves.isEmpty) {
        final val = _evalBoard(entry.next) + 50;
        if (val > bestVal) {
          bestVal = val;
          bestMove = entry.m;
        }
        continue;
      }

      // Deduplicate human clones for speed
      final hUnique = <AtaxxMove>[];
      final hSeen = <math.Point<int>>{};
      for (final hm in humanMoves) {
        if (hm.isClone) {
          if (hSeen.add(math.Point<int>(hm.toR, hm.toC))) hUnique.add(hm);
        } else {
          hUnique.add(hm);
        }
      }

      int worstReply = 999999;
      for (final hm in hUnique) {
        final afterHuman = _simulateMove(entry.next, hm, 0);
        final v = _evalBoard(afterHuman);
        if (v < worstReply) worstReply = v;
      }
      if (worstReply > bestVal) {
        bestVal = worstReply;
        bestMove = entry.m;
      }
    }
    return bestMove;
  }
}

class AtaxxScreen extends StatefulWidget {
  const AtaxxScreen({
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
  State<AtaxxScreen> createState() => _AtaxxScreenState();
}

class _AtaxxScreenState extends State<AtaxxScreen> {
  late AtaxxEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.ataxx);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = AtaxxEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'ataxx_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.ataxx);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 460), () {
        if (!mounted || _engine.isFinished) return;
        final m = _engine.chooseBotMove(_difficulty);
        if (m != null) _executeMove(m, fromBot: true);
      });
    }
  }

  void _onTapCell(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    final selected = _engine.selectedPiece;
    if (selected != null) {
      final matching = _engine
          .movesFrom(selected.x, selected.y)
          .where((m) => m.toR == r && m.toC == c)
          .toList();
      if (matching.isNotEmpty) {
        _executeMove(matching.first);
        return;
      }
    }

    if (_engine.board[r][c] == _engine.currentPlayer) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _engine.selectedPiece = math.Point<int>(r, c));
    } else {
      setState(() => _engine.selectedPiece = null);
    }
  }

  Future<void> _executeMove(AtaxxMove move, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.playMove(move)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.lastInfected.isNotEmpty ? ArcadeSfx.flip : ArcadeSfx.move,
    );

    setState(() {
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.ataxx,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.pieceCounts(),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) _engine.undo();
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {});
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'ataxx_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.ataxx);
    final counts = _engine.pieceCounts();
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is scanning infections...'
            : _engine.lastMoveCausedPass
                ? 'Opponent had no moves — turn passed!'
                : _engine.selectedPiece != null
                    ? 'Green = Clone (1 step) · Amber = Jump (2 steps)'
                    : 'Tap your piece, then clone 1 step or jump 2 steps';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: counts,
      vsBot: _engine.vsBot,
      scoreUnit: ' cells',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Exact tie at ${counts[0]}–${counts[1]} cells!'
          : '$winnerName infected the board with ${counts[_engine.winnerIndex!]} cells!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 20)
              .clamp(220.0, 400.0);

          final cloneTargets = <math.Point<int>>{};
          final jumpTargets = <math.Point<int>>{};
          if (_engine.selectedPiece != null) {
            for (final m in _engine.movesFrom(
              _engine.selectedPiece!.x,
              _engine.selectedPiece!.y,
            )) {
              final pt = math.Point<int>(m.toR, m.toC);
              if (m.isClone) {
                cloneTargets.add(pt);
              } else {
                jumpTargets.add(pt);
              }
            }
          }

          return _StrategyBoardContainer(
            accent: activeColor,
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: side,
              height: side,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: AtaxxEngine.size,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: AtaxxEngine.size * AtaxxEngine.size,
                itemBuilder: (context, idx) {
                  final r = idx ~/ AtaxxEngine.size;
                  final c = idx % AtaxxEngine.size;
                  final owner = _engine.board[r][c];
                  final pt = math.Point<int>(r, c);
                  final isSelected = _engine.selectedPiece == pt;
                  final isClone = cloneTargets.contains(pt);
                  final isJump = jumpTargets.contains(pt);
                  final isInfected = _engine.lastInfected.contains(pt);

                  return GestureDetector(
                    onTap: () => _onTapCell(r, c),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      decoration: BoxDecoration(
                        color: isClone
                            ? ArcadeColors.emerald.withValues(alpha: 0.2)
                            : isJump
                                ? ArcadeColors.amber.withValues(alpha: 0.16)
                                : ArcadeColors.bgSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isSelected
                              ? Colors.white
                              : isClone
                                  ? ArcadeColors.emerald
                                  : isJump
                                      ? ArcadeColors.amber
                                      : isInfected
                                          ? activeColor
                                          : ArcadeColors.borderSubtle,
                          width: isSelected || isClone || isJump ? 1.6 : 0.9,
                        ),
                      ),
                      child: Center(
                        child: owner != -1
                            ? AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: isSelected ? 26 : 22,
                                height: isSelected ? 26 : 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    center: const Alignment(-0.3, -0.3),
                                    colors: <Color>[
                                      Colors.white.withValues(alpha: 0.8),
                                      ArcadeColors.playerColor(owner),
                                      ArcadeColors.playerColor(owner)
                                          .withValues(alpha: 0.6),
                                    ],
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: ArcadeColors.playerColor(owner)
                                          .withValues(alpha: 0.45),
                                      blurRadius: isSelected ? 10 : 4,
                                    ),
                                  ],
                                ),
                              )
                            : (isClone || isJump)
                                ? Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isClone
                                          ? ArcadeColors.emerald
                                          : ArcadeColors.amber,
                                    ),
                                  )
                                : null,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 11. BREAKTHROUGH (GameId.breakthrough)
// ============================================================================

class BreakthroughMove {
  const BreakthroughMove(this.fromR, this.fromC, this.toR, this.toC);
  final int fromR;
  final int fromC;
  final int toR;
  final int toC;
}

class _BreakthroughSnapshot {
  const _BreakthroughSnapshot({
    required this.board,
    required this.currentPlayer,
    required this.moveCount,
  });

  final List<List<int>> board;
  final int currentPlayer;
  final int moveCount;
}

class BreakthroughEngine {
  BreakthroughEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 6;

  bool vsBot;
  late List<List<int>> board; // -1 empty, 0 = P0 (rows 4,5 -> row 0), 1 = P1 (rows 0,1 -> row 5)
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  math.Point<int>? selectedPawn;
  math.Point<int>? lastDestination;
  final List<_BreakthroughSnapshot> _undoStack = <_BreakthroughSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty && !isFinished;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    board = List<List<int>>.generate(size, (r) {
      if (r <= 1) return List<int>.filled(size, 1);
      if (r >= size - 2) return List<int>.filled(size, 0);
      return List<int>.filled(size, -1);
    });
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    selectedPawn = null;
    lastDestination = null;
    _undoStack.clear();
  }

  List<int> pawnCounts([List<List<int>>? b]) {
    final target = b ?? board;
    int p0 = 0;
    int p1 = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (target[r][c] == 0) p0++;
        if (target[r][c] == 1) p1++;
      }
    }
    return <int>[p0, p1];
  }

  List<BreakthroughMove> legalMovesFor(int player, [List<List<int>>? b]) {
    final target = b ?? board;
    final dir = player == 0 ? -1 : 1;
    final enemy = 1 - player;
    final moves = <BreakthroughMove>[];

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (target[r][c] != player) continue;
        final nr = r + dir;
        if (nr < 0 || nr >= size) continue;

        // Straight forward (empty only)
        if (target[nr][c] == -1) {
          moves.add(BreakthroughMove(r, c, nr, c));
        }
        // Diagonally forward (empty or capture)
        for (final dc in const <int>[-1, 1]) {
          final nc = c + dc;
          if (nc >= 0 &&
              nc < size &&
              (target[nr][nc] == -1 || target[nr][nc] == enemy)) {
            moves.add(BreakthroughMove(r, c, nr, nc));
          }
        }
      }
    }
    return moves;
  }

  List<BreakthroughMove> movesFrom(int r, int c) {
    if (board[r][c] != currentPlayer) return const <BreakthroughMove>[];
    return legalMovesFor(currentPlayer)
        .where((m) => m.fromR == r && m.fromC == c)
        .toList();
  }

  bool playMove(BreakthroughMove move) {
    if (isFinished) return false;
    if (board[move.fromR][move.fromC] != currentPlayer) return false;
    final legal = movesFrom(move.fromR, move.fromC)
        .any((m) => m.toR == move.toR && m.toC == move.toC);
    if (!legal) return false;

    _undoStack.add(
      _BreakthroughSnapshot(
        board: <List<int>>[for (final row in board) List<int>.from(row)],
        currentPlayer: currentPlayer,
        moveCount: moveCount,
      ),
    );

    board[move.fromR][move.fromC] = -1;
    board[move.toR][move.toC] = currentPlayer;
    lastDestination = math.Point<int>(move.toR, move.toC);
    selectedPawn = null;
    moveCount++;

    final goalRow = currentPlayer == 0 ? 0 : size - 1;
    final counts = pawnCounts();
    if (move.toR == goalRow || counts[1 - currentPlayer] == 0) {
      isFinished = true;
      winnerIndex = currentPlayer;
    } else {
      currentPlayer = 1 - currentPlayer;
    }
    return true;
  }

  bool undo() {
    if (!canUndo) return false;
    final snap = _undoStack.removeLast();
    board = snap.board;
    currentPlayer = snap.currentPlayer;
    moveCount = snap.moveCount;
    isFinished = false;
    winnerIndex = null;
    selectedPawn = null;
    lastDestination = null;
    return true;
  }

  int _evaluate(List<List<int>> b) {
    int score = 0;
    int p0Count = 0;
    int p1Count = 0;

    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final cell = b[r][c];
        if (cell == 1) {
          p1Count++;
          if (r == size - 1) return 50000;
          score += 120 + r * r * 14 + (c == 0 || c == size - 1 ? 0 : 8);
          // Protection bonus
          if (r - 1 >= 0) {
            if (c - 1 >= 0 && b[r - 1][c - 1] == 1) score += 10;
            if (c + 1 < size && b[r - 1][c + 1] == 1) score += 10;
          }
        } else if (cell == 0) {
          p0Count++;
          if (r == 0) return -50000;
          final prog = (size - 1) - r;
          score -= 120 + prog * prog * 14 + (c == 0 || c == size - 1 ? 0 : 8);
          if (r + 1 < size) {
            if (c - 1 >= 0 && b[r + 1][c - 1] == 0) score -= 10;
            if (c + 1 < size && b[r + 1][c + 1] == 0) score -= 10;
          }
        }
      }
    }
    if (p0Count == 0) return 50000;
    if (p1Count == 0) return -50000;
    return score;
  }

  int _alphaBeta(
    List<List<int>> b,
    int player,
    int depth,
    int alpha,
    int beta,
  ) {
    final eval = _evaluate(b);
    if (eval.abs() >= 40000) {
      return eval > 0 ? eval + depth * 50 : eval - depth * 50;
    }
    if (depth == 0) return eval;

    final moves = legalMovesFor(player, b);
    if (moves.isEmpty) return eval;

    // Move ordering: goal advances & captures first
    moves.sort((a, cMove) {
      int pa = (b[a.toR][a.toC] != -1 ? 40 : 0) +
          (player == 1 ? a.toR : (size - 1 - a.toR)) * 5;
      int pb = (b[cMove.toR][cMove.toC] != -1 ? 40 : 0) +
          (player == 1 ? cMove.toR : (size - 1 - cMove.toR)) * 5;
      return pb.compareTo(pa);
    });

    if (player == 1) {
      int best = -999999;
      for (final m in moves) {
        final captured = b[m.toR][m.toC];
        b[m.fromR][m.fromC] = -1;
        b[m.toR][m.toC] = 1;
        final val = _alphaBeta(b, 0, depth - 1, alpha, beta);
        b[m.fromR][m.fromC] = 1;
        b[m.toR][m.toC] = captured;
        best = math.max(best, val);
        alpha = math.max(alpha, best);
        if (alpha >= beta) break;
      }
      return best;
    } else {
      int best = 999999;
      for (final m in moves) {
        final captured = b[m.toR][m.toC];
        b[m.fromR][m.fromC] = -1;
        b[m.toR][m.toC] = 0;
        final val = _alphaBeta(b, 1, depth - 1, alpha, beta);
        b[m.fromR][m.fromC] = 0;
        b[m.toR][m.toC] = captured;
        best = math.min(best, val);
        beta = math.min(beta, best);
        if (alpha >= beta) break;
      }
      return best;
    }
  }

  BreakthroughMove? chooseBotMove(
    BotDifficulty difficulty, [
    math.Random? rng,
  ]) {
    final random = rng ?? math.Random();
    final moves = legalMovesFor(1);
    if (moves.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      if (random.nextDouble() < 0.5) {
        for (final m in moves) {
          if (m.toR == size - 1) return m;
        }
      }
      return moves[random.nextInt(moves.length)];
    }

    // Immediate win
    for (final m in moves) {
      if (m.toR == size - 1) return m;
    }

    final b = <List<int>>[for (final row in board) List<int>.from(row)];
    final depth = difficulty == BotDifficulty.hard ? 2 : 4;

    int bestScore = -999999;
    BreakthroughMove bestMove = moves.first;

    for (final m in moves) {
      final captured = b[m.toR][m.toC];
      b[m.fromR][m.fromC] = -1;
      b[m.toR][m.toC] = 1;
      final score = _alphaBeta(b, 0, depth - 1, -999999, 999999) +
          (difficulty == BotDifficulty.hard ? random.nextInt(25) : 0);
      b[m.fromR][m.fromC] = 1;
      b[m.toR][m.toC] = captured;
      if (score > bestScore) {
        bestScore = score;
        bestMove = m;
      }
    }
    return bestMove;
  }
}

class BreakthroughScreen extends StatefulWidget {
  const BreakthroughScreen({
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
  State<BreakthroughScreen> createState() => _BreakthroughScreenState();
}

class _BreakthroughScreenState extends State<BreakthroughScreen> {
  late BreakthroughEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty = cfg?.difficulty ??
        snap?.difficulty ??
        widget.cache.difficultyFor(GameId.breakthrough);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = BreakthroughEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'brk_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.breakthrough);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _engine.isFinished) return;
        final m = _engine.chooseBotMove(_difficulty);
        if (m != null) _executeMove(m, fromBot: true);
      });
    }
  }

  void _onTapCell(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    final selected = _engine.selectedPawn;
    if (selected != null) {
      final matching = _engine
          .movesFrom(selected.x, selected.y)
          .where((m) => m.toR == r && m.toC == c)
          .toList();
      if (matching.isNotEmpty) {
        _executeMove(matching.first);
        return;
      }
    }

    if (_engine.board[r][c] == _engine.currentPlayer) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _engine.selectedPawn = math.Point<int>(r, c));
    } else {
      setState(() => _engine.selectedPawn = null);
    }
  }

  Future<void> _executeMove(
    BreakthroughMove move, {
    bool fromBot = false,
  }) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    final wasCapture = _engine.board[move.toR][move.toC] != -1;
    if (!_engine.playMove(move)) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      wasCapture ? ArcadeSfx.capture : ArcadeSfx.move,
    );

    setState(() {
      if (_engine.isFinished) _showVictoryOverlay = true;
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0
            ? ArcadeSfx.lose
            : ArcadeSfx.win,
      );
      final isNew = await widget.cache.recordResult(
        gameId: GameId.breakthrough,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.pawnCounts(),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isNew);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.vsBot) {
      if (!_engine.canUndo) return;
      _engine.undo();
      if (_engine.currentPlayer == 1 && _engine.canUndo) _engine.undo();
    } else {
      if (!_engine.undo()) return;
    }
    setState(() {});
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'brk_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.breakthrough);
    final counts = _engine.pawnCounts();
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is running Alpha-Beta search...'
            : _engine.selectedPawn != null
                ? 'Tap a highlighted square to advance or capture diagonally'
                : _engine.currentPlayer == 0
                    ? 'Cyan: Break through to TOP row · Tap a pawn'
                    : 'Coral: Break through to BOTTOM row · Tap a pawn';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: counts,
      vsBot: _engine.vsBot,
      scoreUnit: ' pawns',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: '$winnerName breached the enemy backline!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !isBotTurn ? _handleUndo : null,
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 20)
              .clamp(220.0, 400.0);

          final targets = _engine.selectedPawn != null
              ? _engine
                  .movesFrom(_engine.selectedPawn!.x, _engine.selectedPawn!.y)
                  .map((m) => math.Point<int>(m.toR, m.toC))
                  .toSet()
              : const <math.Point<int>>{};

          return _StrategyBoardContainer(
            accent: activeColor,
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: side,
              height: side,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: BreakthroughEngine.size,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: BreakthroughEngine.size * BreakthroughEngine.size,
                itemBuilder: (context, idx) {
                  final r = idx ~/ BreakthroughEngine.size;
                  final c = idx % BreakthroughEngine.size;
                  final owner = _engine.board[r][c];
                  final pt = math.Point<int>(r, c);
                  final isSelected = _engine.selectedPawn == pt;
                  final isTarget = targets.contains(pt);
                  final isCapture = isTarget && owner != -1;
                  final isDark = (r + c).isOdd;

                  Color bg = isDark
                      ? ArcadeColors.bgSurface
                      : ArcadeColors.bgElevated.withValues(alpha: 0.72);
                  if (r == 0) {
                    bg = Color.lerp(bg, ArcadeColors.cyan, 0.14)!;
                  } else if (r == BreakthroughEngine.size - 1) {
                    bg = Color.lerp(bg, ArcadeColors.coral, 0.14)!;
                  }
                  if (isCapture) {
                    bg = ArcadeColors.coral.withValues(alpha: 0.34);
                  } else if (isTarget) {
                    bg = ArcadeColors.emerald.withValues(alpha: 0.22);
                  }

                  return GestureDetector(
                    onTap: () => _onTapCell(r, c),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isSelected
                              ? Colors.white
                              : isCapture
                                  ? ArcadeColors.coral
                                  : isTarget
                                      ? ArcadeColors.emerald
                                      : _engine.lastDestination == pt
                                          ? ArcadeColors.amber
                                          : ArcadeColors.borderSubtle,
                          width: isSelected || isTarget ? 1.7 : 0.9,
                        ),
                      ),
                      child: Center(
                        child: owner != -1
                            ? AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: isSelected ? 30 : 25,
                                height: isSelected ? 30 : 25,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: ArcadeColors.playerColor(owner),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.45),
                                    width: 1.4,
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: ArcadeColors.playerColor(owner)
                                          .withValues(alpha: 0.4),
                                      blurRadius: isSelected ? 10 : 4,
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  owner == 0
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: ArcadeColors.bgDeep,
                                ),
                              )
                            : isTarget
                                ? Container(
                                    width: 9,
                                    height: 9,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: ArcadeColors.emerald,
                                    ),
                                  )
                                : null,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 12. ISOLA (GameId.isola)
// ============================================================================

enum IsolaTurnPhase { moveQueen, shatterTile }

class IsolaEngine {
  IsolaEngine({this.vsBot = false}) {
    reset(nextVsBot: vsBot);
  }

  static const int size = 6;
  static const List<List<int>> _dirs8 = <List<int>>[
    <int>[-1, -1],
    <int>[-1, 0],
    <int>[-1, 1],
    <int>[0, -1],
    <int>[0, 1],
    <int>[1, -1],
    <int>[1, 0],
    <int>[1, 1],
  ];

  bool vsBot;
  late List<List<bool>> shattered;
  late List<math.Point<int>> queens;
  int currentPlayer = 0;
  IsolaTurnPhase phase = IsolaTurnPhase.moveQueen;
  int moveCount = 0;
  int shatteredCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    shattered = List<List<bool>>.generate(
      size,
      (_) => List<bool>.filled(size, false),
    );
    queens = <math.Point<int>>[
      const math.Point<int>(5, 2),
      const math.Point<int>(0, 3),
    ];
    currentPlayer = 0;
    phase = IsolaTurnPhase.moveQueen;
    moveCount = 0;
    shatteredCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  List<math.Point<int>> legalQueenMoves(
    int player, [
    List<List<bool>>? shat,
    List<math.Point<int>>? qPos,
  ]) {
    final s = shat ?? shattered;
    final qs = qPos ?? queens;
    final me = qs[player];
    final opp = qs[1 - player];
    final moves = <math.Point<int>>[];

    for (final d in _dirs8) {
      final nr = me.x + d[0];
      final nc = me.y + d[1];
      if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
      if (s[nr][nc]) continue;
      if (nr == opp.x && nc == opp.y) continue;
      moves.add(math.Point<int>(nr, nc));
    }
    return moves;
  }

  List<math.Point<int>> legalShatterTiles() {
    final tiles = <math.Point<int>>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (!shattered[r][c] &&
            !(queens[0].x == r && queens[0].y == c) &&
            !(queens[1].x == r && queens[1].y == c)) {
          tiles.add(math.Point<int>(r, c));
        }
      }
    }
    return tiles;
  }

  List<int> mobilityScores() => <int>[
        legalQueenMoves(0).length,
        legalQueenMoves(1).length,
      ];

  bool moveQueen(int r, int c) {
    if (isFinished || phase != IsolaTurnPhase.moveQueen) return false;
    final target = math.Point<int>(r, c);
    if (!legalQueenMoves(currentPlayer).contains(target)) return false;

    queens[currentPlayer] = target;
    phase = IsolaTurnPhase.shatterTile;
    return true;
  }

  bool shatterTile(int r, int c) {
    if (isFinished || phase != IsolaTurnPhase.shatterTile) return false;
    if (r < 0 || r >= size || c < 0 || c >= size) return false;
    if (shattered[r][c]) return false;
    if ((queens[0].x == r && queens[0].y == c) ||
        (queens[1].x == r && queens[1].y == c)) {
      return false;
    }

    shattered[r][c] = true;
    shatteredCount++;
    moveCount++;

    final nextPlayer = 1 - currentPlayer;
    if (legalQueenMoves(nextPlayer).isEmpty) {
      isFinished = true;
      winnerIndex = currentPlayer;
    } else if (legalQueenMoves(currentPlayer).isEmpty &&
        legalQueenMoves(nextPlayer).length == 1) {
      currentPlayer = nextPlayer;
      phase = IsolaTurnPhase.moveQueen;
    } else {
      currentPlayer = nextPlayer;
      phase = IsolaTurnPhase.moveQueen;
    }
    return true;
  }

  int _reachableArea(
    int player,
    List<List<bool>> shat,
    List<math.Point<int>> qs,
  ) {
    final visited = List<List<bool>>.generate(
      size,
      (_) => List<bool>.filled(size, false),
    );
    final start = qs[player];
    final opp = qs[1 - player];
    final q = Queue<math.Point<int>>()..add(start);
    visited[start.x][start.y] = true;
    int count = 0;

    while (q.isNotEmpty) {
      final cur = q.removeFirst();
      for (final d in _dirs8) {
        final nr = cur.x + d[0];
        final nc = cur.y + d[1];
        if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
        if (visited[nr][nc] || shat[nr][nc]) continue;
        if (nr == opp.x && nc == opp.y) continue;
        visited[nr][nc] = true;
        count++;
        q.add(math.Point<int>(nr, nc));
      }
    }
    return count;
  }

  ({math.Point<int> move, math.Point<int> shatter})? chooseBotTurn(
    BotDifficulty difficulty, [
    math.Random? rng,
  ]) {
    final random = rng ?? math.Random();
    final moves = legalQueenMoves(1);
    if (moves.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      final m = moves[random.nextInt(moves.length)];
      final oldQ = queens[1];
      queens[1] = m;
      final shatters = legalShatterTiles();
      queens[1] = oldQ;
      if (shatters.isEmpty) return null;
      return (move: m, shatter: shatters[random.nextInt(shatters.length)]);
    }

    final shatCopy = <List<bool>>[
      for (final row in shattered) List<bool>.from(row),
    ];
    final qCopy = List<math.Point<int>>.from(queens);

    double bestScore = -1e9;
    math.Point<int> bestMove = moves.first;
    math.Point<int>? bestShatter;

    for (final m in moves) {
      qCopy[1] = m;

      // Candidate shatter tiles: prioritize human's 8 neighbors & adjacent ring
      final candidates = <math.Point<int>>{};
      final hp = qCopy[0];
      for (int dr = -2; dr <= 2; dr++) {
        for (int dc = -2; dc <= 2; dc++) {
          final nr = hp.x + dr;
          final nc = hp.y + dc;
          if (nr < 0 || nr >= size || nc < 0 || nc >= size) continue;
          if (!shatCopy[nr][nc] &&
              !(qCopy[0].x == nr && qCopy[0].y == nc) &&
              !(qCopy[1].x == nr && qCopy[1].y == nc)) {
            candidates.add(math.Point<int>(nr, nc));
          }
        }
      }
      if (candidates.isEmpty) {
        for (int r = 0; r < size; r++) {
          for (int c = 0; c < size; c++) {
            if (!shatCopy[r][c] &&
                !(qCopy[0].x == r && qCopy[0].y == c) &&
                !(qCopy[1].x == r && qCopy[1].y == c)) {
              candidates.add(math.Point<int>(r, c));
            }
          }
        }
      }

      for (final sh in candidates) {
        shatCopy[sh.x][sh.y] = true;
        final humanMob = legalQueenMoves(0, shatCopy, qCopy).length;
        if (humanMob == 0) {
          return (move: m, shatter: sh);
        }
        final botMob = legalQueenMoves(1, shatCopy, qCopy).length;

        double score = botMob * 14.0 - humanMob * 24.0;
        // Prefer center positions for bot queen
        score -= ((m.x - 2.5).abs() + (m.y - 2.5).abs()) * 2.2;
        // Extra bonus for shattering directly next to human
        if ((sh.x - hp.x).abs() <= 1 && (sh.y - hp.y).abs() <= 1) {
          score += 10.0;
        }

        if (difficulty == BotDifficulty.superHard) {
          final botArea = _reachableArea(1, shatCopy, qCopy);
          final humanArea = _reachableArea(0, shatCopy, qCopy);
          score += (botArea - humanArea) * 2.8;
        } else {
          score += random.nextDouble() * 5.0;
        }

        shatCopy[sh.x][sh.y] = false;
        if (score > bestScore) {
          bestScore = score;
          bestMove = m;
          bestShatter = sh;
        }
      }
    }

    if (bestShatter == null) return null;
    return (move: bestMove, shatter: bestShatter);
  }
}

class IsolaScreen extends StatefulWidget {
  const IsolaScreen({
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
  State<IsolaScreen> createState() => _IsolaScreenState();
}

class _IsolaScreenState extends State<IsolaScreen> {
  late IsolaEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _difficulty =
        cfg?.difficulty ?? snap?.difficulty ?? widget.cache.difficultyFor(GameId.isola);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = IsolaEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
    _sessionId = 'iso_${DateTime.now().millisecondsSinceEpoch}';
    _startClock();
    widget.cache.markGameOpened(GameId.isola);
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
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished) return;
        final plan = _engine.chooseBotTurn(_difficulty);
        if (plan == null) return;
        setState(() {
          _engine.moveQueen(plan.move.x, plan.move.y);
        });
        ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

        _botTimer = Timer(const Duration(milliseconds: 360), () async {
          if (!mounted || _engine.isFinished) return;
          _engine.shatterTile(plan.shatter.x, plan.shatter.y);
          ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
          setState(() {
            if (_engine.isFinished) _showVictoryOverlay = true;
          });
          if (_engine.isFinished) {
            await _recordFinish();
          }
        });
      });
    }
  }

  Future<void> _recordFinish() async {
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );
    final isNew = await widget.cache.recordResult(
      gameId: GameId.isola,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: _engine.mobilityScores(),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (mounted) setState(() => _isNewHighScore = isNew);
  }

  Future<void> _onTapTile(int r, int c) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_engine.phase == IsolaTurnPhase.moveQueen) {
      if (_engine.moveQueen(r, c)) {
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
        setState(() {});
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
      return;
    }

    if (_engine.shatterTile(r, c)) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
      setState(() {
        if (_engine.isFinished) _showVictoryOverlay = true;
      });
      if (_engine.isFinished) {
        await _recordFinish();
      } else {
        _maybeTriggerBot();
      }
    } else {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'iso_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.isola);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotTurn =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotTurn
            ? 'Bot (${_difficulty.label}) is plotting a mobility trap...'
            : _engine.phase == IsolaTurnPhase.moveQueen
                ? 'Step 1: Move your Queen 1 square in any direction'
                : 'Step 2: Tap any empty tile to SHATTER it permanently';

    final winnerName = _engine.winnerIndex != null
        ? _strategyPlayerName(
            _engine.winnerIndex!,
            vsBot: _engine.vsBot,
            playerNames: _playerNames,
          )
        : '';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.mobilityScores(),
      vsBot: _engine.vsBot,
      scoreUnit: ' exits',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '$winnerName stranded the rival Queen with zero escape tiles!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onToggleBot: () => _restart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final side = math
              .min(constraints.maxWidth - 20, constraints.maxHeight - 44)
              .clamp(220.0, 390.0);

          final legalMoves = _engine.phase == IsolaTurnPhase.moveQueen &&
                  !isBotTurn &&
                  !_engine.isFinished
              ? _engine.legalQueenMoves(_engine.currentPlayer).toSet()
              : const <math.Point<int>>{};

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: (_engine.phase == IsolaTurnPhase.shatterTile
                          ? ArcadeColors.coral
                          : activeColor)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _engine.phase == IsolaTurnPhase.shatterTile
                        ? ArcadeColors.coral
                        : activeColor,
                  ),
                ),
                child: Text(
                  _engine.phase == IsolaTurnPhase.moveQueen
                      ? 'PHASE 1/2 · MOVE QUEEN'
                      : 'PHASE 2/2 · SHATTER TILE',
                  style: TextStyle(
                    color: _engine.phase == IsolaTurnPhase.shatterTile
                        ? ArcadeColors.coral
                        : activeColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _StrategyBoardContainer(
                accent: _engine.phase == IsolaTurnPhase.shatterTile
                    ? ArcadeColors.coral
                    : activeColor,
                padding: const EdgeInsets.all(10),
                child: SizedBox(
                  width: side,
                  height: side,
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: IsolaEngine.size,
                      mainAxisSpacing: 5,
                      crossAxisSpacing: 5,
                    ),
                    itemCount: IsolaEngine.size * IsolaEngine.size,
                    itemBuilder: (context, idx) {
                      final r = idx ~/ IsolaEngine.size;
                      final c = idx % IsolaEngine.size;
                      final pt = math.Point<int>(r, c);
                      final isShattered = _engine.shattered[r][c];
                      final isQ0 = _engine.queens[0] == pt;
                      final isQ1 = _engine.queens[1] == pt;
                      final queenOwner = isQ0 ? 0 : (isQ1 ? 1 : -1);
                      final isMoveTarget = legalMoves.contains(pt);
                      final canShatterHere =
                          _engine.phase == IsolaTurnPhase.shatterTile &&
                              !isBotTurn &&
                              !_engine.isFinished &&
                              !isShattered &&
                              queenOwner == -1;

                      return GestureDetector(
                        onTap: () => _onTapTile(r, c),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: isShattered
                                ? Colors.black.withValues(alpha: 0.55)
                                : isMoveTarget
                                    ? activeColor.withValues(alpha: 0.22)
                                    : canShatterHere
                                        ? ArcadeColors.bgElevated
                                        : ArcadeColors.bgSurface,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: isShattered
                                  ? Colors.white.withValues(alpha: 0.04)
                                  : isMoveTarget
                                      ? activeColor
                                      : canShatterHere
                                          ? ArcadeColors.coral
                                              .withValues(alpha: 0.45)
                                          : ArcadeColors.borderSubtle,
                              width: isMoveTarget ? 1.7 : 1.0,
                            ),
                          ),
                          child: Center(
                            child: isShattered
                                ? Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color:
                                        ArcadeColors.textMuted.withValues(alpha: 0.45),
                                  )
                                : queenOwner != -1
                                    ? Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: ArcadeColors.playerColor(
                                              queenOwner),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: queenOwner ==
                                                    _engine.currentPlayer
                                                ? 2.0
                                                : 1.0,
                                          ),
                                          boxShadow: <BoxShadow>[
                                            BoxShadow(
                                              color: ArcadeColors.playerColor(
                                                      queenOwner)
                                                  .withValues(alpha: 0.5),
                                              blurRadius: 8,
                                            ),
                                          ],
                                        ),
                                        child: const Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 15,
                                          color: ArcadeColors.bgDeep,
                                        ),
                                      )
                                    : isMoveTarget
                                        ? Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: activeColor,
                                            ),
                                          )
                                        : null,
                          ),
                        ),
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
