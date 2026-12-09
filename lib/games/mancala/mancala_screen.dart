import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'mancala_engine.dart';

class MancalaScreen extends StatefulWidget {
  const MancalaScreen({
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
  State<MancalaScreen> createState() => _MancalaScreenState();
}

class _MancalaScreenState extends State<MancalaScreen> {
  late MancalaEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int? _highlightedPit;
  bool _isAnimatingSow = false;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.mancala);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = MancalaEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.mancala);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = MancalaEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'man_${DateTime.now().millisecondsSinceEpoch}';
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
        gameId: GameId.mancala,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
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

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 500), () {
        if (!mounted || _engine.isFinished || _isAnimatingSow) return;
        final pit = _engine.chooseBotPit(difficulty: _difficulty);
        if (pit != null) {
          _playPit(pit, fromBot: true);
        }
      });
    }
  }

  Future<void> _playPit(int pitIndex, {bool fromBot = false}) async {
    if (_isAnimatingSow || _engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final result = _engine.sowPit(pitIndex);
    if (result == null) return;

    _isAnimatingSow = true;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

    for (final stepPit in result.sownPath) {
      if (!mounted) return;
      setState(() => _highlightedPit = stepPit);
      await Future<void>.delayed(const Duration(milliseconds: 65));
    }

    if (!mounted) return;
    if (result.capturedCount > 0 || result.earnedBonusTurn) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    }

    setState(() {
      _highlightedPit = null;
      _isAnimatingSow = false;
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
    if (_isAnimatingSow) return;
    _botTimer?.cancel();
    if (_engine.undo()) {
      setState(() => _highlightedPit = null);
      _saveToCache();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    if (_isAnimatingSow) return;
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'man_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _highlightedPit = null;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.mancala);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotThinking) {
      status = 'Bot (${_difficulty.label}) is choosing a pit...';
    } else if (_engine.lastCaptureCount > 0) {
      status = 'CAPTURED ${_engine.lastCaptureCount} seeds!';
    } else if (_engine.earnedExtraTurn) {
      status = 'STORE BONUS! Go again!';
    } else {
      status = 'Tap a glowing pit on your row';
    }

    final scores = _engine.scores();

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: scores,
      vsBot: _engine.vsBot,
      scoreUnit: ' seeds',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Balanced 24–24 Mancala tie!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} banked ${scores[_engine.winnerIndex!]} seeds!',
      showVictoryOverlay: _showVictoryOverlay,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onUndo: _engine.canUndo && !_isAnimatingSow ? _handleUndo : null,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      board: LayoutBuilder(
        builder: (context, constraints) {
          final isTallNarrow = constraints.maxHeight > constraints.maxWidth * 1.15;
          if (isTallNarrow) {
            return _buildVerticalBoard(activeColor, isBotThinking);
          }
          return _buildHorizontalBoard(activeColor, isBotThinking);
        },
      ),
    );
  }

  /// Horizontal classic Mancala tray for wide phones, tablets, and landscape.
  Widget _buildHorizontalBoard(Color activeColor, bool isBotThinking) {
    return AspectRatio(
      aspectRatio: 1.72,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(26),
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
        child: Row(
          children: <Widget>[
            // Left Store: Player 2 (index 13)
            Expanded(
              flex: 2,
              child: _StorePit(
                count: _engine.pits[13],
                color: ArcadeColors.playerColor(1),
                label: _engine.vsBot ? 'AI' : 'P2',
                highlighted: _highlightedPit == 13,
              ),
            ),
            const SizedBox(width: 8),
            // Center 2 rows x 6 pits
            Expanded(
              flex: 10,
              child: Column(
                children: <Widget>[
                  // P2 top row: 12 -> 7
                  Expanded(
                    child: Row(
                      children: List<Widget>.generate(6, (i) {
                        final pitIdx = 12 - i;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: _SeedPit(
                              count: _engine.pits[pitIdx],
                              ownerColor: ArcadeColors.playerColor(1),
                              canTap: !isBotThinking &&
                                  !_isAnimatingSow &&
                                  _engine.canSow(pitIdx),
                              highlighted: _highlightedPit == pitIdx,
                              onTap: () => _playPit(pitIdx),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  // P1 bottom row: 0 -> 5
                  Expanded(
                    child: Row(
                      children: List<Widget>.generate(6, (i) {
                        final pitIdx = i;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: _SeedPit(
                              count: _engine.pits[pitIdx],
                              ownerColor: ArcadeColors.playerColor(0),
                              canTap: !isBotThinking &&
                                  !_isAnimatingSow &&
                                  _engine.canSow(pitIdx),
                              highlighted: _highlightedPit == pitIdx,
                              onTap: () => _playPit(pitIdx),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Right Store: Player 1 (index 6)
            Expanded(
              flex: 2,
              child: _StorePit(
                count: _engine.pits[6],
                color: ArcadeColors.playerColor(0),
                label: 'P1',
                highlighted: _highlightedPit == 6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Vertical compact Mancala tray for tall portrait phones so pits stay large and easy to tap.
  Widget _buildVerticalBoard(Color activeColor, bool isBotThinking) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(26),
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
          children: <Widget>[
            // Top Store: Player 2 (index 13)
            SizedBox(
              height: 58,
              child: _StorePit(
                count: _engine.pits[13],
                color: ArcadeColors.playerColor(1),
                label: _engine.vsBot ? 'AI STORE' : 'P2 STORE',
                highlighted: _highlightedPit == 13,
                horizontal: true,
              ),
            ),
            const SizedBox(height: 8),
            // 6 pairs of vertical columns (left: P0 0..5 going down, right: P1 12..7 going up)
            Expanded(
              child: Column(
                children: List<Widget>.generate(6, (row) {
                  final p0Pit = row; // 0..5 top-to-bottom on left
                  final p1Pit = 12 - row; // 12..7 top-to-bottom on right
                  return Expanded(
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: _SeedPit(
                              count: _engine.pits[p0Pit],
                              ownerColor: ArcadeColors.playerColor(0),
                              canTap: !isBotThinking &&
                                  !_isAnimatingSow &&
                                  _engine.canSow(p0Pit),
                              highlighted: _highlightedPit == p0Pit,
                              onTap: () => _playPit(p0Pit),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: _SeedPit(
                              count: _engine.pits[p1Pit],
                              ownerColor: ArcadeColors.playerColor(1),
                              canTap: !isBotThinking &&
                                  !_isAnimatingSow &&
                                  _engine.canSow(p1Pit),
                              highlighted: _highlightedPit == p1Pit,
                              onTap: () => _playPit(p1Pit),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 8),
            // Bottom Store: Player 1 (index 6)
            SizedBox(
              height: 58,
              child: _StorePit(
                count: _engine.pits[6],
                color: ArcadeColors.playerColor(0),
                label: 'P1 STORE',
                highlighted: _highlightedPit == 6,
                horizontal: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorePit extends StatelessWidget {
  const _StorePit({
    required this.count,
    required this.color,
    required this.label,
    required this.highlighted,
    this.horizontal = false,
  });

  final int count;
  final Color color;
  final String label;
  final bool highlighted;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: highlighted ? 0.24 : 0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: highlighted ? 0.95 : 0.45),
          width: highlighted ? 2 : 1.3,
        ),
      ),
      child: horizontal
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                    letterSpacing: 0.7,
                  ),
                ),
                Text(
                  '$count',
                  style: const TextStyle(
                    color: ArcadeColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$count',
                  style: const TextStyle(
                    color: ArcadeColors.textPrimary,
                    fontWeight: FontWeight.w900,
                    fontSize: 24,
                  ),
                ),
              ],
            ),
    );
  }
}

class _SeedPit extends StatelessWidget {
  const _SeedPit({
    required this.count,
    required this.ownerColor,
    required this.canTap,
    required this.highlighted,
    required this.onTap,
  });

  final int count;
  final Color ownerColor;
  final bool canTap;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canTap ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: highlighted
              ? ownerColor.withValues(alpha: 0.28)
              : canTap
                  ? ownerColor.withValues(alpha: 0.12)
                  : ArcadeColors.bgSurface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlighted
                ? ownerColor
                : canTap
                    ? ownerColor.withValues(alpha: 0.75)
                    : ArcadeColors.borderSubtle,
            width: highlighted || canTap ? 1.8 : 1.0,
          ),
          boxShadow: canTap
              ? <BoxShadow>[
                  BoxShadow(
                    color: ownerColor.withValues(alpha: 0.16),
                    blurRadius: 8,
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (count > 0)
              CustomPaint(
                painter: _SeedClusterPainter(
                  count: count,
                  color: ownerColor,
                ),
                size: Size.infinite,
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: ArcadeColors.bgDeep.withValues(alpha: 0.76),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  color: count > 0
                      ? ArcadeColors.textPrimary
                      : ArcadeColors.textMuted,
                  fontSize: 13,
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

class _SeedClusterPainter extends CustomPainter {
  _SeedClusterPainter({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxDots = math.min(count, 10);
    final ringR = math.min(size.width, size.height) * 0.28;
    final dotR = math.min(size.width, size.height) * 0.085;
    final paint = Paint()..color = color.withValues(alpha: 0.72);

    for (int i = 0; i < maxDots; i++) {
      final a = (i * 2 * math.pi) / maxDots;
      final r = i.isEven ? ringR : ringR * 0.62;
      final pos = c + Offset(math.cos(a) * r, math.sin(a) * r);
      canvas.drawCircle(pos, dotR, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SeedClusterPainter oldDelegate) =>
      oldDelegate.count != count || oldDelegate.color != color;
}
