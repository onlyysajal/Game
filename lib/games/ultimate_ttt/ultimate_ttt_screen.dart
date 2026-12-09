import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'ultimate_ttt_engine.dart';

class UltimateTttScreen extends StatefulWidget {
  const UltimateTttScreen({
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
  State<UltimateTttScreen> createState() => _UltimateTttScreenState();
}

class _UltimateTttScreenState extends State<UltimateTttScreen> {
  late UltimateTttEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  math.Point<int>? _lastMove;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.ultimateTicTacToe);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = UltimateTttEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ??
          widget.cache.difficultyFor(GameId.ultimateTicTacToe);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = UltimateTttEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'uttt_${DateTime.now().millisecondsSinceEpoch}';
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

  Future<void> _saveToCache() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.ultimateTicTacToe,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: _engine.miniBoardScores(),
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

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(difficulty: _difficulty);
        if (move != null) {
          _playCell(move.x, move.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _playCell(int boardIdx, int cellIdx,
      {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final prevMiniWinner = _engine.miniWinners[boardIdx];
    if (!_engine.playMove(boardIdx, cellIdx)) return;

    if (_engine.miniWinners[boardIdx] != prevMiniWinner) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    }

    setState(() {
      _lastMove = math.Point<int>(boardIdx, cellIdx);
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
    _maybeTriggerBot();
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo()) {
      setState(() => _lastMove = null);
      _saveToCache();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'uttt_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _lastMove = null;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.ultimateTicTacToe);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotThinking
            ? 'Bot (${_difficulty.label}) is plotting...'
            : _engine.activeBoard == null
                ? 'FREE CHOICE — play any glowing sector'
                : 'Play inside the glowing sector';

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.miniBoardScores(),
      vsBot: _engine.vsBot,
      scoreUnit: ' boards',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'All 9 sectors locked in a strategic draw!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} aligned 3 sectors in ${_engine.moveCount} moves!',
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
                color: activeColor.withValues(alpha: 0.14),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            children: List<Widget>.generate(3, (macroR) {
              return Expanded(
                child: Row(
                  children: List<Widget>.generate(3, (macroC) {
                    final boardIdx = macroR * 3 + macroC;
                    final miniWinner = _engine.miniWinners[boardIdx];
                    final isPlayable =
                        !isBotThinking && _engine.isMiniBoardPlayable(boardIdx);
                    final isMacroWinCell =
                        _engine.winningMacroLine.contains(boardIdx);

                    final borderColor = isMacroWinCell
                        ? ArcadeColors.playerColor(_engine.winnerIndex ?? 0)
                        : isPlayable
                            ? activeColor
                            : ArcadeColors.borderSubtle;

                    return Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.all(4),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: isMacroWinCell
                              ? borderColor.withValues(alpha: 0.2)
                              : isPlayable
                                  ? activeColor.withValues(alpha: 0.08)
                                  : ArcadeColors.bgSurface
                                      .withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: borderColor.withValues(
                              alpha: isPlayable || isMacroWinCell ? 0.92 : 0.25,
                            ),
                            width: isPlayable || isMacroWinCell ? 2.0 : 1.0,
                          ),
                          boxShadow: isPlayable
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: activeColor.withValues(alpha: 0.2),
                                    blurRadius: 10,
                                  ),
                                ]
                              : const <BoxShadow>[],
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            // 3x3 mini-board cells
                            Column(
                              children: List<Widget>.generate(3, (r) {
                                return Expanded(
                                  child: Row(
                                    children: List<Widget>.generate(3, (c) {
                                      final cellIdx = r * 3 + c;
                                      final owner =
                                          _engine.cells[boardIdx][cellIdx];
                                      final canTap = isPlayable &&
                                          _engine.canPlay(boardIdx, cellIdx);
                                      final isLatest = _lastMove ==
                                          math.Point<int>(boardIdx, cellIdx);

                                      return Expanded(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: canTap
                                              ? () =>
                                                  _playCell(boardIdx, cellIdx)
                                              : null,
                                          child: Container(
                                            margin: const EdgeInsets.all(1.5),
                                            decoration: BoxDecoration(
                                              color: isLatest
                                                  ? activeColor.withValues(
                                                      alpha: 0.14)
                                                  : Colors.white.withValues(
                                                      alpha: 0.03),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: owner != null
                                                ? Opacity(
                                                    opacity: miniWinner != null
                                                        ? 0.24
                                                        : 1.0,
                                                    child: _MarkWidget(
                                                      player: owner,
                                                      animateIn: isLatest,
                                                    ),
                                                  )
                                                : null,
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                );
                              }),
                            ),
                            // Overlay when mini-board is claimed or drawn
                            if (miniWinner != null)
                              IgnorePointer(
                                child: Center(
                                  child: miniWinner == -1
                                      ? Icon(
                                          Icons.remove_rounded,
                                          color: ArcadeColors.textMuted
                                              .withValues(alpha: 0.8),
                                          size: 36,
                                        )
                                      : TweenAnimationBuilder<double>(
                                          tween: Tween<double>(
                                              begin: 0.5, end: 1.0),
                                          duration:
                                              const Duration(milliseconds: 260),
                                          curve: Curves.easeOutBack,
                                          builder: (context, scale, child) =>
                                              Transform.scale(
                                                  scale: scale, child: child),
                                          child: FractionallySizedBox(
                                            widthFactor: 0.68,
                                            heightFactor: 0.68,
                                            child: _MarkWidget(
                                              player: miniWinner,
                                              strokeScale: 1.6,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                          ],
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

class _MarkWidget extends StatelessWidget {
  const _MarkWidget({
    required this.player,
    this.animateIn = false,
    this.strokeScale = 1.0,
  });

  final int player;
  final bool animateIn;
  final double strokeScale;

  @override
  Widget build(BuildContext context) {
    final child = CustomPaint(
      painter: _MarkPainter(
        isX: player == 0,
        color: ArcadeColors.playerColor(player),
        strokeScale: strokeScale,
      ),
      size: Size.infinite,
    );

    if (!animateIn) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.35, end: 1.0),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      builder: (context, scale, _) => Transform.scale(scale: scale, child: child),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({
    required this.isX,
    required this.color,
    required this.strokeScale,
  });

  final bool isX;
  final Color color;
  final double strokeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final pad = side * 0.24;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: side - pad * 2,
      height: side - pad * 2,
    );
    final strokeW = math.max(2.2, side * 0.13 * strokeScale);

    final glow = Paint()
      ..color = color.withValues(alpha: 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW * 1.9
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    final main = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round;

    if (isX) {
      canvas.drawLine(rect.topLeft, rect.bottomRight, glow);
      canvas.drawLine(rect.topRight, rect.bottomLeft, glow);
      canvas.drawLine(rect.topLeft, rect.bottomRight, main);
      canvas.drawLine(rect.topRight, rect.bottomLeft, main);
    } else {
      canvas.drawOval(rect, glow);
      canvas.drawOval(rect, main);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) =>
      oldDelegate.isX != isX ||
      oldDelegate.color != color ||
      oldDelegate.strokeScale != strokeScale;
}
