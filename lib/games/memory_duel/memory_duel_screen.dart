import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'memory_duel_engine.dart';

class MemoryDuelScreen extends StatefulWidget {
  const MemoryDuelScreen({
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
  State<MemoryDuelScreen> createState() => _MemoryDuelScreenState();
}

class _MemoryDuelScreenState extends State<MemoryDuelScreen> {
  late MemoryDuelEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _mismatchTimer;
  Timer? _botTimer;
  bool _showVictoryOverlay = false;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  static const List<Color> _symbolColors = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
    Color(0xFF4CC9F0),
    Color(0xFFF72585),
    Color(0xFF80ED99),
    Color(0xFFFF9F1C),
    Color(0xFF7209B7),
    Color(0xFF3A86FF),
    Color(0xFFFF595E),
  ];

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.memoryDuel);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = MemoryDuelEngine.fromJson(snap.payload);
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
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.memoryDuel);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = MemoryDuelEngine(
        pairCount: 8,
        playerCount: _vsBot ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2),
      );
      _sessionId = 'mem_${DateTime.now().millisecondsSinceEpoch}';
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
    _mismatchTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_vsBot &&
        !_engine.isFinished &&
        !_engine.hasPendingMismatch &&
        _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted || _engine.isFinished || _engine.hasPendingMismatch) {
          return;
        }
        final idx = _engine.chooseBotCard(_difficulty);
        if (idx != null) {
          _handleCardTap(idx, fromBot: true);
        }
      });
    }
  }

  Future<void> _saveToCache() async {
    await widget.cache.saveGameState(
      CachedGameState(
        gameId: GameId.memoryDuel,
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

  void _handleCardTap(int index, {bool fromBot = false}) {
    if (_vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    final outcome = _engine.flipCard(index, botDifficulty: _difficulty);
    if (outcome == MemoryFlipOutcome.ignored) return;

    if (outcome == MemoryFlipOutcome.matched) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        if (_engine.isFinished) {
          _showVictoryOverlay = true;
        }
      });
      if (_engine.isFinished) {
        ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
        ArcadeAudioService.instance.playSfx(
          _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
        );
      }
      _saveToCache();
      _maybeTriggerBotTurn();
      return;
    }

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {});

    if (outcome == MemoryFlipOutcome.mismatched) {
      _mismatchTimer?.cancel();
      _mismatchTimer = Timer(const Duration(milliseconds: 720), () {
        if (!mounted) return;
        setState(() {
          _engine.resolveMismatch();
        });
        _saveToCache();
        _maybeTriggerBotTurn();
      });
    } else {
      _saveToCache();
      _maybeTriggerBotTurn();
    }
  }

  void _handleRestart({int? playerCount, int? pairCount, bool? nextVsBot}) {
    _mismatchTimer?.cancel();
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(
        playerCount: _vsBot ? 2 : playerCount,
        pairCount: pairCount,
      );
      _sessionId = 'mem_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBotTurn();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.memoryDuel);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (_engine.hasPendingMismatch) {
      status = 'No match — switching turn...';
    } else if (isBotThinking) {
      status = 'Bot (${_difficulty.label}) is flipping a card...';
    } else if (_engine.streak > 0) {
      status = 'Matched! ${_engine.streak}× streak — go again!';
    } else {
      status = 'Flip 2 matching neon cards';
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
      playerCount: _engine.playerCount,
      scores: _engine.scores(),
      scoreUnit: ' pairs',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Tie game across ${_engine.pairCount} neon pairs!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!)} matched the most pairs in ${_engine.moveCount} turns!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: null,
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
          children: <int>[8, 12].map((pairs) {
            final selected = _engine.pairCount == pairs;
            return GestureDetector(
              onTap: () {
                if (!selected) {
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  _handleRestart(pairCount: pairs);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? ArcadeColors.cyan.withValues(alpha: 0.22)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  pairs == 8 ? '4×4' : '4×6',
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
      board: AspectRatio(
        aspectRatio: _engine.cols / _engine.rows,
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
                color: activeColor.withValues(alpha: 0.14),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            children: List<Widget>.generate(_engine.rows, (r) {
              return Expanded(
                child: Row(
                  children: List<Widget>.generate(_engine.cols, (c) {
                    final idx = r * _engine.cols + c;
                    final symbolId = _engine.symbols[idx];
                    final owner = _engine.matchedBy[idx];
                    final revealed = _engine.isCardVisible(idx);
                    final cardAccent = owner != null
                        ? ArcadeColors.playerColor(owner)
                        : _symbolColors[symbolId % _symbolColors.length];

                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(4.5),
                        child: _MemoryFlipCard(
                          revealed: revealed,
                          matchedOwner: owner,
                          symbolId: symbolId,
                          symbolColor: cardAccent,
                          activeTurnColor: activeColor,
                          onTap: () => _handleCardTap(idx),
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

class _MemoryFlipCard extends StatelessWidget {
  const _MemoryFlipCard({
    required this.revealed,
    required this.matchedOwner,
    required this.symbolId,
    required this.symbolColor,
    required this.activeTurnColor,
    required this.onTap,
  });

  final bool revealed;
  final int? matchedOwner;
  final int symbolId;
  final Color symbolColor;
  final Color activeTurnColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: revealed ? null : onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: revealed ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
        builder: (context, t, _) {
          final isFront = t >= 0.5;
          final angle = t * math.pi;

          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0018)
              ..rotateY(angle),
            child: isFront
                ? Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(math.pi),
                    child: Container(
                      decoration: BoxDecoration(
                        color: matchedOwner != null
                            ? symbolColor.withValues(alpha: 0.16)
                            : ArcadeColors.bgElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: symbolColor.withValues(
                            alpha: matchedOwner != null ? 0.85 : 0.6,
                          ),
                          width: matchedOwner != null ? 1.8 : 1.3,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: symbolColor.withValues(
                              alpha: matchedOwner != null ? 0.25 : 0.12,
                            ),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: CustomPaint(
                          painter: _NeonSymbolPainter(
                            symbolId: symbolId,
                            color: symbolColor,
                          ),
                          size: Size.infinite,
                        ),
                      ),
                    ),
                  )
                : Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          ArcadeColors.bgElevated,
                          ArcadeColors.bgSurface,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: activeTurnColor.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeTurnColor.withValues(alpha: 0.22),
                          border: Border.all(
                            color: activeTurnColor.withValues(alpha: 0.5),
                            width: 1.4,
                          ),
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

class _NeonSymbolPainter extends CustomPainter {
  _NeonSymbolPainter({
    required this.symbolId,
    required this.color,
  });

  final int symbolId;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.38;

    final glow = Paint()
      ..color = color.withValues(alpha: 0.36)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()..color = color.withValues(alpha: 0.26);

    switch (symbolId % 12) {
      case 0: // Diamond
        final path = Path()
          ..moveTo(c.dx, c.dy - r)
          ..lineTo(c.dx + r * 0.85, c.dy)
          ..lineTo(c.dx, c.dy + r)
          ..lineTo(c.dx - r * 0.85, c.dy)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 1: // Bolt
        final path = Path()
          ..moveTo(c.dx + r * 0.2, c.dy - r)
          ..lineTo(c.dx - r * 0.48, c.dy + r * 0.08)
          ..lineTo(c.dx + r * 0.05, c.dy + r * 0.08)
          ..lineTo(c.dx - r * 0.2, c.dy + r)
          ..lineTo(c.dx + r * 0.48, c.dy - r * 0.08)
          ..lineTo(c.dx - r * 0.05, c.dy - r * 0.08)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 2: // 5-point Star
        final path = _starPath(c, r, r * 0.44, 5);
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 3: // Target Rings
        canvas.drawCircle(c, r * 0.9, glow);
        canvas.drawCircle(c, r * 0.9, stroke);
        canvas.drawCircle(c, r * 0.42, fill);
        canvas.drawCircle(c, r * 0.42, stroke);

      case 4: // Triangle Prism
        final path = Path()
          ..moveTo(c.dx, c.dy - r * 0.92)
          ..lineTo(c.dx + r * 0.9, c.dy + r * 0.72)
          ..lineTo(c.dx - r * 0.9, c.dy + r * 0.72)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 5: // Hexagon
        final path = _polygonPath(c, r * 0.92, 6);
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 6: // Crown
        final path = Path()
          ..moveTo(c.dx - r * 0.85, c.dy + r * 0.6)
          ..lineTo(c.dx - r * 0.9, c.dy - r * 0.45)
          ..lineTo(c.dx - r * 0.35, c.dy + r * 0.05)
          ..lineTo(c.dx, c.dy - r * 0.75)
          ..lineTo(c.dx + r * 0.35, c.dy + r * 0.05)
          ..lineTo(c.dx + r * 0.9, c.dy - r * 0.45)
          ..lineTo(c.dx + r * 0.85, c.dy + r * 0.6)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 7: // Infinity / Double Loop
        canvas.drawCircle(c + Offset(-r * 0.44, 0), r * 0.42, glow);
        canvas.drawCircle(c + Offset(r * 0.44, 0), r * 0.42, glow);
        canvas.drawCircle(c + Offset(-r * 0.44, 0), r * 0.42, stroke);
        canvas.drawCircle(c + Offset(r * 0.44, 0), r * 0.42, stroke);

      case 8: // Plus Cross
        final p = Path()
          ..moveTo(c.dx - r * 0.85, c.dy)
          ..lineTo(c.dx + r * 0.85, c.dy)
          ..moveTo(c.dx, c.dy - r * 0.85)
          ..lineTo(c.dx, c.dy + r * 0.85);
        canvas.drawPath(p, glow);
        canvas.drawPath(p, stroke);
        canvas.drawCircle(c, r * 0.25, fill);

      case 9: // Hourglass
        final path = Path()
          ..moveTo(c.dx - r * 0.72, c.dy - r * 0.85)
          ..lineTo(c.dx + r * 0.72, c.dy - r * 0.85)
          ..lineTo(c.dx - r * 0.72, c.dy + r * 0.85)
          ..lineTo(c.dx + r * 0.72, c.dy + r * 0.85)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      case 10: // Shield
        final path = Path()
          ..moveTo(c.dx, c.dy - r * 0.95)
          ..lineTo(c.dx + r * 0.82, c.dy - r * 0.55)
          ..lineTo(c.dx + r * 0.65, c.dy + r * 0.35)
          ..lineTo(c.dx, c.dy + r * 0.95)
          ..lineTo(c.dx - r * 0.65, c.dy + r * 0.35)
          ..lineTo(c.dx - r * 0.82, c.dy - r * 0.55)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);

      default: // 4-point Spark
        final path = _starPath(c, r, r * 0.32, 4);
        canvas.drawPath(path, fill);
        canvas.drawPath(path, glow);
        canvas.drawPath(path, stroke);
    }
  }

  Path _polygonPath(Offset c, double r, int sides) {
    final path = Path();
    for (int i = 0; i < sides; i++) {
      final a = -math.pi / 2 + (i * 2 * math.pi / sides);
      final pt = c + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  Path _starPath(Offset c, double outerR, double innerR, int points) {
    final path = Path();
    for (int i = 0; i < points * 2; i++) {
      final radius = i.isEven ? outerR : innerR;
      final a = -math.pi / 2 + (i * math.pi / points);
      final pt = c + Offset(math.cos(a) * radius, math.sin(a) * radius);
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
  bool shouldRepaint(covariant _NeonSymbolPainter oldDelegate) =>
      oldDelegate.symbolId != symbolId || oldDelegate.color != color;
}
