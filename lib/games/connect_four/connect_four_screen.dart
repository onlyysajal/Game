import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'connect_four_engine.dart';

class ConnectFourScreen extends StatefulWidget {
  const ConnectFourScreen({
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
  State<ConnectFourScreen> createState() => _ConnectFourScreenState();
}

class _ConnectFourScreenState extends State<ConnectFourScreen>
    with SingleTickerProviderStateMixin {
  late ConnectFourEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  late final AnimationController _dropController;
  int? _animatingRow;
  int? _animatingCol;
  int? _animatingPlayer;
  int? _hoveredCol;
  bool _isAnimating = false;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _dropController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.connectFour);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = ConnectFourEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.connectFour);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = ConnectFourEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      if (snap != null && snap.scores.length == 2 && cfg == null) {
        _engine.roundWins = List<int>.from(snap.scores);
      }
      _sessionId = 'c4_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
    }
    _showVictoryOverlay = _engine.isFinished;
    _maybeTriggerBotTurn();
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
    _dropController.dispose();
    super.dispose();
  }

  Future<void> _saveToCache() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.connectFour,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: List<int>.from(_engine.roundWins),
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

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished || _isAnimating) return;
        final col = _engine.chooseBotColumn(difficulty: _difficulty);
        _playColumn(col, fromBot: true);
      });
    }
  }

  Future<void> _playColumn(int col, {bool fromBot = false}) async {
    if (_isAnimating || _engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    if (!_engine.canDrop(col)) return;

    final droppingPlayer = _engine.currentPlayer;
    final targetRow = _engine.dropDisc(col);
    if (targetRow == null) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    _isAnimating = true;
    _animatingRow = targetRow;
    _animatingCol = col;
    _animatingPlayer = droppingPlayer;
    _hoveredCol = col;

    _dropController.duration =
        Duration(milliseconds: 230 + targetRow * 36);
    setState(() {});

    await _dropController.forward(from: 0);
    if (!mounted) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    setState(() {
      _isAnimating = false;
      _animatingRow = null;
      _animatingCol = null;
      _animatingPlayer = null;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
    }
    await _saveToCache();
    _maybeTriggerBotTurn();
  }

  void _handleUndo() {
    if (_isAnimating) return;
    _botTimer?.cancel();
    if (_engine.undo()) {
      setState(() {});
      _saveToCache();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    if (_isAnimating) return;
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.resetRound(nextVsBot: nextVsBot);
      _sessionId = 'c4_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.connectFour);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking = _engine.vsBot &&
        !_engine.isFinished &&
        _engine.currentPlayer == 1;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.roundWins,
      vsBot: _engine.vsBot,
      scoreUnit: ' wins',
      statusBanner: _engine.isFinished
          ? null
          : isBotThinking
              ? 'Bot (${_difficulty.label}) is calculating drop...'
              : 'Tap any column to drop your disc',
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Grid full — deadlocked tie in ${_engine.moveCount} drops!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} connected 4 in ${_engine.moveCount} drops!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo && !_isAnimating ? _handleUndo : null,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      board: AspectRatio(
        aspectRatio: _engine.cols / (_engine.rows + 0.72),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final colW = constraints.maxWidth / _engine.cols;
            final headerH = colW * 0.68;
            final boardH = constraints.maxHeight - headerH;
            final rowH = boardH / _engine.rows;
            final discRadius = math.min(colW, rowH) * 0.38;

            return Column(
              children: <Widget>[
                // Top ghost disc drop-preview rail
                SizedBox(
                  height: headerH,
                  child: Row(
                    children: List<Widget>.generate(_engine.cols, (c) {
                      final canDrop = _engine.canDrop(c) &&
                          !_isAnimating &&
                          !isBotThinking;
                      final showGhost = canDrop && _hoveredCol == c;
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: canDrop ? () => _playColumn(c) : null,
                          child: Center(
                            child: AnimatedOpacity(
                              opacity: showGhost ? 0.9 : 0.22,
                              duration: const Duration(milliseconds: 140),
                              child: canDrop
                                  ? Container(
                                      width: discRadius * 1.45,
                                      height: discRadius * 1.45,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: activeColor.withValues(
                                            alpha: showGhost ? 0.85 : 0.2),
                                        border: Border.all(
                                          color: activeColor,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.arrow_downward_rounded,
                                        size: discRadius * 0.85,
                                        color: showGhost
                                            ? ArcadeColors.bgDeep
                                            : activeColor,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                // Main 7x6 grid board
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF10192D),
                      borderRadius: BorderRadius.circular(22),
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
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          // Interactive column hit-targets
                          Row(
                            children: List<Widget>.generate(_engine.cols, (c) {
                              final canDrop = _engine.canDrop(c) &&
                                  !_isAnimating &&
                                  !isBotThinking;
                              return Expanded(
                                child: MouseRegion(
                                  onEnter: (_) =>
                                      setState(() => _hoveredCol = c),
                                  onExit: (_) =>
                                      setState(() => _hoveredCol = null),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: canDrop
                                        ? (_) =>
                                            setState(() => _hoveredCol = c)
                                        : null,
                                    onTap: canDrop ? () => _playColumn(c) : null,
                                    child: Container(
                                      color: _hoveredCol == c && canDrop
                                          ? activeColor.withValues(alpha: 0.05)
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                          // Static & animated discs + winning laser line
                          IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _dropController,
                              builder: (context, _) {
                                return CustomPaint(
                                  painter: _ConnectFourPainter(
                                    engine: _engine,
                                    animRow: _animatingRow,
                                    animCol: _animatingCol,
                                    animPlayer: _animatingPlayer,
                                    dropProgress: Curves.bounceOut
                                        .transform(_dropController.value),
                                  ),
                                  size: Size.infinite,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ConnectFourPainter extends CustomPainter {
  _ConnectFourPainter({
    required this.engine,
    required this.animRow,
    required this.animCol,
    required this.animPlayer,
    required this.dropProgress,
  });

  final ConnectFourEngine engine;
  final int? animRow;
  final int? animCol;
  final int? animPlayer;
  final double dropProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final cellW = size.width / engine.cols;
    final cellH = size.height / engine.rows;
    final radius = math.min(cellW, cellH) * 0.37;

    final winSet = engine.winningCells.toSet();

    for (int r = 0; r < engine.rows; r++) {
      for (int c = 0; c < engine.cols; c++) {
        final center = Offset((c + 0.5) * cellW, (r + 0.5) * cellH);

        // Recessed socket
        canvas.drawCircle(
          center,
          radius,
          Paint()..color = ArcadeColors.bgDeep,
        );
        canvas.drawCircle(
          center,
          radius,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.08)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );

        final owner = engine.board[r][c];
        final isAnimatingCell =
            animRow == r && animCol == c && animPlayer != null;
        if (owner != null && !isAnimatingCell) {
          _drawDisc(
            canvas,
            center,
            radius,
            ArcadeColors.playerColor(owner),
            isWinning: winSet.contains(math.Point<int>(r, c)),
          );
        }
      }
    }

    // Draw falling disc
    if (animRow != null && animCol != null && animPlayer != null) {
      final startY = -cellH * 0.5;
      final endY = (animRow! + 0.5) * cellH;
      final curY = startY + (endY - startY) * dropProgress;
      final center = Offset((animCol! + 0.5) * cellW, curY);
      _drawDisc(
        canvas,
        center,
        radius,
        ArcadeColors.playerColor(animPlayer!),
      );
    }

    // Draw laser line through winning cells
    if (engine.winningCells.length >= 2) {
      final first = engine.winningCells.first;
      final last = engine.winningCells.last;
      final p1 = Offset((first.y + 0.5) * cellW, (first.x + 0.5) * cellH);
      final p2 = Offset((last.y + 0.5) * cellW, (last.x + 0.5) * cellH);
      final winColor = ArcadeColors.playerColor(engine.winnerIndex ?? 0);

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = winColor.withValues(alpha: 0.45)
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.92)
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawDisc(
    Canvas canvas,
    Offset center,
    double radius,
    Color color, {
    bool isWinning = false,
  }) {
    final glow = Paint()
      ..color = color.withValues(alpha: isWinning ? 0.65 : 0.32)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, isWinning ? 12 : 6);
    canvas.drawCircle(center, radius, glow);

    final disc = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.3),
        colors: <Color>[
          Colors.white.withValues(alpha: 0.72),
          color,
          Color.lerp(color, Colors.black, 0.35)!,
        ],
        stops: const <double>[0.0, 0.35, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius * 0.94, disc);

    // Inner tactile ring
    canvas.drawCircle(
      center,
      radius * 0.64,
      Paint()
        ..color = Colors.white.withValues(alpha: isWinning ? 0.7 : 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isWinning ? 2.4 : 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _ConnectFourPainter oldDelegate) => true;
}
