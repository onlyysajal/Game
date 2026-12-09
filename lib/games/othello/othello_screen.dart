import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'othello_engine.dart';

class OthelloScreen extends StatefulWidget {
  const OthelloScreen({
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
  State<OthelloScreen> createState() => _OthelloScreenState();
}

class _OthelloScreenState extends State<OthelloScreen> {
  late OthelloEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  math.Point<int>? _lastPlaced;
  Set<math.Point<int>> _lastFlipped = const <math.Point<int>>{};
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.othello);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = OthelloEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.othello);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = OthelloEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'oth_${DateTime.now().millisecondsSinceEpoch}';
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
        gameId: GameId.othello,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: _engine.discCounts(),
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
      _botTimer = Timer(const Duration(milliseconds: 480), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(difficulty: _difficulty);
        if (move != null) {
          _playCell(move.x, move.y, fromBot: true);
        }
      });
    }
  }

  Future<void> _playCell(int r, int c, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final result = _engine.playMove(r, c);
    if (result == null) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _lastPlaced = math.Point<int>(r, c);
      _lastFlipped = result.flipped.toSet();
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
      setState(() {
        _lastPlaced = null;
        _lastFlipped = const <math.Point<int>>{};
      });
      _saveToCache();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'oth_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _lastPlaced = null;
      _lastFlipped = const <math.Point<int>>{};
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.othello);
    final counts = _engine.discCounts();
    final total = math.max(1, counts[0] + counts[1]);
    final validMoves = _engine.validMoveSet;
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final status = _engine.isFinished
        ? null
        : isBotThinking
            ? 'Bot (${_difficulty.label}) is reading the board...'
            : _engine.lastMoveCausedPass
                ? 'No legal moves — turn passed!'
                : '${validMoves.length} legal moves available';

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
      scoreUnit: ' discs',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Perfect 32–32 territory split!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} controls ${counts[_engine.winnerIndex!]} of ${counts[0] + counts[1]} discs!',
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
      board: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Live territory dominance bar
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      flex: math.max(1, (counts[0] * 100 / total).round()),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 350),
                        color: ArcadeColors.playerColor(0),
                      ),
                    ),
                    Expanded(
                      flex: math.max(1, (counts[1] * 100 / total).round()),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 350),
                        color: ArcadeColors.playerColor(1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1824),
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
                child: Column(
                  children: List<Widget>.generate(OthelloEngine.size, (r) {
                    return Expanded(
                      child: Row(
                        children: List<Widget>.generate(OthelloEngine.size, (c) {
                          final owner = _engine.board[r][c];
                          final pt = math.Point<int>(r, c);
                          final isValid =
                              !isBotThinking && validMoves.contains(pt);
                          final isLastPlaced = _lastPlaced == pt;
                          final wasFlipped = _lastFlipped.contains(pt);

                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: isValid ? () => _playCell(r, c) : null,
                              child: Container(
                                margin: const EdgeInsets.all(1.6),
                                decoration: BoxDecoration(
                                  color: isLastPlaced
                                      ? activeColor.withValues(alpha: 0.12)
                                      : const Color(0xFF132234),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isValid
                                        ? activeColor.withValues(alpha: 0.45)
                                        : Colors.white.withValues(alpha: 0.05),
                                  ),
                                ),
                                child: Center(
                                  child: owner != null
                                      ? _OthelloDisc(
                                          owner: owner,
                                          isNew: isLastPlaced,
                                          isFlipped: wasFlipped,
                                        )
                                      : isValid
                                          ? _LegalMoveHint(color: activeColor)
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
        ],
      ),
    );
  }
}

class _LegalMoveHint extends StatelessWidget {
  const _LegalMoveHint({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: 0.36,
      heightFactor: 0.36,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: 0.72),
            width: 1.8,
          ),
          color: color.withValues(alpha: 0.14),
        ),
      ),
    );
  }
}

class _OthelloDisc extends StatelessWidget {
  const _OthelloDisc({
    required this.owner,
    required this.isNew,
    required this.isFlipped,
  });

  final int owner;
  final bool isNew;
  final bool isFlipped;

  @override
  Widget build(BuildContext context) {
    final targetColor = ArcadeColors.playerColor(owner);
    final oldColor = ArcadeColors.playerColor(1 - owner);

    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('${owner}_${isFlipped}_$isNew'),
      tween: Tween<double>(begin: isFlipped ? 0.0 : (isNew ? 0.25 : 1.0), end: 1.0),
      duration: Duration(milliseconds: isFlipped ? 340 : 210),
      curve: isFlipped ? Curves.easeInOutCubic : Curves.easeOutBack,
      builder: (context, t, _) {
        final angle = isFlipped ? t * math.pi : 0.0;
        final displayColor = isFlipped && t < 0.5 ? oldColor : targetColor;
        final scale = isNew ? (0.4 + 0.6 * t) : 1.0;

        return Transform.scale(
          scale: scale,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0018)
              ..rotateY(angle),
            child: FractionallySizedBox(
              widthFactor: 0.76,
              heightFactor: 0.76,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.32, -0.32),
                    colors: <Color>[
                      Colors.white.withValues(alpha: 0.7),
                      displayColor,
                      Color.lerp(displayColor, Colors.black, 0.38)!,
                    ],
                    stops: const <double>[0.0, 0.38, 1.0],
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: displayColor.withValues(alpha: 0.38),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
