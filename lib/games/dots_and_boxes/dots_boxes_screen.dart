import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'dots_boxes_engine.dart';

class DotsBoxesScreen extends StatefulWidget {
  const DotsBoxesScreen({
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
  State<DotsBoxesScreen> createState() => _DotsBoxesScreenState();
}

class _DotsBoxesScreenState extends State<DotsBoxesScreen>
    with SingleTickerProviderStateMixin {
  late DotsBoxesEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  late final AnimationController _edgeAnimController;
  DotsEdgeMove? _lastMove;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _edgeAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.dotsAndBoxes);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = DotsBoxesEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _vsBot = snap.vsBot;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.dotsAndBoxes);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = DotsBoxesEngine(
        boxSize: 4,
        playerCount: _vsBot ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      );
      _sessionId = 'db_${DateTime.now().millisecondsSinceEpoch}';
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
    _edgeAnimController.dispose();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 380), () {
        if (!mounted || _engine.isFinished) return;
        final edge = _engine.chooseBotEdge(_difficulty);
        if (edge != null) {
          _applyEdge(edge.orientation, edge.row, edge.col);
        }
      });
    }
  }

  Future<void> _saveToCache() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.dotsAndBoxes,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: _engine.scores(),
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

  void _handleBoardTap(Offset localPos, double boardSide) {
    if (_engine.isFinished) return;
    if (_vsBot && _engine.currentPlayer == 1) return;
    const pad = 24.0;
    final usable = boardSide - pad * 2;
    if (usable <= 0) return;
    final step = usable / _engine.boxSize;

    EdgeOrientation? bestOrientation;
    int bestR = -1;
    int bestC = -1;
    double bestDist = step * 0.42;

    for (int r = 0; r <= _engine.boxSize; r++) {
      for (int c = 0; c < _engine.boxSize; c++) {
        if (!_engine.isEdgeFree(EdgeOrientation.horizontal, r, c)) continue;
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + (c + 1) * step, pad + r * step);
        final dist = _distanceToSegment(localPos, p1, p2);
        if (dist < bestDist) {
          bestDist = dist;
          bestOrientation = EdgeOrientation.horizontal;
          bestR = r;
          bestC = c;
        }
      }
    }

    for (int r = 0; r < _engine.boxSize; r++) {
      for (int c = 0; c <= _engine.boxSize; c++) {
        if (!_engine.isEdgeFree(EdgeOrientation.vertical, r, c)) continue;
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + c * step, pad + (r + 1) * step);
        final dist = _distanceToSegment(localPos, p1, p2);
        if (dist < bestDist) {
          bestDist = dist;
          bestOrientation = EdgeOrientation.vertical;
          bestR = r;
          bestC = c;
        }
      }
    }

    if (bestOrientation == null) return;
    _applyEdge(bestOrientation, bestR, bestC);
  }

  void _applyEdge(EdgeOrientation orientation, int r, int c) {
    final move = _engine.claimEdge(orientation, r, c);
    if (move == null) return;

    if (move.capturedBoxes.isNotEmpty) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    }

    setState(() {
      _lastMove = move;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });
    _edgeAnimController.forward(from: 0);
    if (_engine.isFinished) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
    }
    _saveToCache();
    _maybeTriggerBotTurn();
  }

  double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final ap = p - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq == 0) return ap.distance;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / lenSq).clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  void _handleUndo() {
    _botTimer?.cancel();
    if (_engine.undo()) {
      setState(() => _lastMove = null);
      _saveToCache();
    }
  }

  void _handleRestart({int? playerCount, int? boxSize, bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(
        playerCount: _vsBot ? 2 : playerCount,
        boxSize: boxSize,
      );
      _sessionId = 'db_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _lastMove = null;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.dotsAndBoxes);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotThinking
            ? 'Bot (${_difficulty.label}) is drawing an edge...'
            : _engine.lastCapturedCount > 0
                ? '+${_engine.lastCapturedCount} BOX! Go again!'
                : 'Tap between any two adjacent dots';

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
      playerCount: _engine.playerCount,
      scores: _engine.scores(),
      scoreUnit: ' box',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Tie game across ${_engine.boxSize * _engine.boxSize} territory boxes!'
          : 'Territory conquered in ${_engine.moveCount} lines!',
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
      onChangePlayerCount: (count) => _handleRestart(playerCount: count),
      extraControl: Container(
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <int>[4, 5].map((size) {
            final selected = _engine.boxSize == size;
            return GestureDetector(
              onTap: () {
                if (!selected) {
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _handleRestart(boxSize: size);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? ArcadeColors.amber.withValues(alpha: 0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${size}×$size',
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
      board: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = math.min(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) =>
                  _handleBoardTap(details.localPosition, side),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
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
                child: AnimatedBuilder(
                  animation: _edgeAnimController,
                  builder: (context, _) {
                    return CustomPaint(
                      painter: _DotsBoxesPainter(
                        engine: _engine,
                        lastMove: _lastMove,
                        animT: Curves.easeOutCubic
                            .transform(_edgeAnimController.value),
                      ),
                      size: Size.square(side),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DotsBoxesPainter extends CustomPainter {
  _DotsBoxesPainter({
    required this.engine,
    required this.lastMove,
    required this.animT,
  });

  final DotsBoxesEngine engine;
  final DotsEdgeMove? lastMove;
  final double animT;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 24.0;
    final usable = size.width - pad * 2;
    final step = usable / engine.boxSize;

    // 1. Draw captured boxes
    for (int r = 0; r < engine.boxSize; r++) {
      for (int c = 0; c < engine.boxSize; c++) {
        final owner = engine.boxes[r][c];
        if (owner == null) continue;
        final color = ArcadeColors.playerColor(owner);
        final rect = Rect.fromLTWH(
          pad + c * step + 4,
          pad + r * step + 4,
          step - 8,
          step - 8,
        );

        final isJustCaptured = lastMove != null &&
            lastMove!.capturedBoxes.contains(math.Point<int>(r, c));
        final scale = isJustCaptured ? (0.4 + 0.6 * animT) : 1.0;

        canvas.save();
        canvas.translate(rect.center.dx, rect.center.dy);
        canvas.scale(scale);
        final localRect = Rect.fromCenter(
          center: Offset.zero,
          width: rect.width,
          height: rect.height,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(localRect, const Radius.circular(10)),
          Paint()..color = color.withValues(alpha: 0.24),
        );

        final tp = TextPainter(
          text: TextSpan(
            text: ArcadeColors.playerLabels[owner],
            style: TextStyle(
              color: color,
              fontSize: (step * 0.3).clamp(11.0, 20.0),
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }

    // 2. Draw guide dashed/faint lines for unclaimed edges
    final guidePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (int r = 0; r <= engine.boxSize; r++) {
      for (int c = 0; c < engine.boxSize; c++) {
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + (c + 1) * step, pad + r * step);
        final owner = engine.hEdges[r][c];
        if (owner == null) {
          canvas.drawLine(p1, p2, guidePaint);
        } else {
          final isLatest = lastMove?.orientation == EdgeOrientation.horizontal &&
              lastMove?.row == r &&
              lastMove?.col == c;
          _drawLaserEdge(
            canvas,
            p1,
            p2,
            ArcadeColors.playerColor(owner),
            progress: isLatest ? animT : 1.0,
          );
        }
      }
    }

    for (int r = 0; r < engine.boxSize; r++) {
      for (int c = 0; c <= engine.boxSize; c++) {
        final p1 = Offset(pad + c * step, pad + r * step);
        final p2 = Offset(pad + c * step, pad + (r + 1) * step);
        final owner = engine.vEdges[r][c];
        if (owner == null) {
          canvas.drawLine(p1, p2, guidePaint);
        } else {
          final isLatest = lastMove?.orientation == EdgeOrientation.vertical &&
              lastMove?.row == r &&
              lastMove?.col == c;
          _drawLaserEdge(
            canvas,
            p1,
            p2,
            ArcadeColors.playerColor(owner),
            progress: isLatest ? animT : 1.0,
          );
        }
      }
    }

    // 3. Draw luminous dots on top
    final dotGlow = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final dotCore = Paint()..color = ArcadeColors.textPrimary;

    for (int r = 0; r <= engine.boxSize; r++) {
      for (int c = 0; c <= engine.boxSize; c++) {
        final pos = Offset(pad + c * step, pad + r * step);
        canvas.drawCircle(pos, 5.5, dotGlow);
        canvas.drawCircle(pos, 4.2, dotCore);
      }
    }
  }

  void _drawLaserEdge(
    Canvas canvas,
    Offset p1,
    Offset p2,
    Color color, {
    double progress = 1.0,
  }) {
    final end = Offset.lerp(p1, p2, progress)!;
    canvas.drawLine(
      p1,
      end,
      Paint()
        ..color = color.withValues(alpha: 0.42)
        ..strokeWidth = 8.5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawLine(
      p1,
      end,
      Paint()
        ..color = color
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _DotsBoxesPainter oldDelegate) => true;
}
