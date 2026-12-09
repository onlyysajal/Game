import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'checkers_engine.dart';

class CheckersScreen extends StatefulWidget {
  const CheckersScreen({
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
  State<CheckersScreen> createState() => _CheckersScreenState();
}

class _CheckersScreenState extends State<CheckersScreen> {
  late CheckersEngine _engine;
  late String _sessionId;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  math.Point<int>? _selectedPiece;
  math.Point<int>? _lastTarget;
  bool _showVictoryOverlay = false;

  @override
  void initState() {
    super.initState();
    _restoreOrInit();
    _startClock();
    widget.cache.markGameOpened(GameId.checkers);
  }

  void _restoreOrInit() {
    final snap = widget.initialSnapshot;
    final cfg = widget.launchConfig;
    if (snap != null && !snap.isFinished && cfg == null) {
      _engine = CheckersEngine.fromJson(snap.payload);
      _sessionId = snap.sessionId;
      _elapsedSeconds = snap.durationSeconds;
      _selectedPiece = _engine.lockedJumpPiece;
      _difficulty = snap.difficulty;
      _nextDifficulty = _difficulty;
      _playerNames = snap.playerNames.isNotEmpty
          ? snap.playerNames
          : widget.cache.playerNames;
    } else {
      _difficulty =
          cfg?.difficulty ?? widget.cache.difficultyFor(GameId.checkers);
      _nextDifficulty = _difficulty;
      _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
      _engine = CheckersEngine(vsBot: cfg?.vsBot ?? snap?.vsBot ?? false);
      _sessionId = 'chk_${DateTime.now().millisecondsSinceEpoch}';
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
        gameId: GameId.checkers,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        activePlayer: _engine.currentPlayer,
        moveCount: _engine.moveCount,
        scores: _engine.pieceCounts(),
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
      _botTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _engine.isFinished) return;
        final move = _engine.chooseBotMove(difficulty: _difficulty);
        if (move != null) {
          _executeMove(move, fromBot: true);
        }
      });
    }
  }

  void _handleSquareTap(int r, int c) {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer == 1) return;

    if (_selectedPiece != null) {
      final selectedMoves =
          _engine.legalMovesForPiece(_selectedPiece!.x, _selectedPiece!.y);
      final targetMoves =
          selectedMoves.where((m) => m.toRow == r && m.toCol == c);
      if (targetMoves.isNotEmpty) {
        _executeMove(targetMoves.first);
        return;
      }
    }

    if (_engine.lockedJumpPiece == null) {
      final pieceMoves = _engine.legalMovesForPiece(r, c);
      if (pieceMoves.isNotEmpty) {
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        setState(() {
          _selectedPiece = math.Point<int>(r, c);
        });
      }
    }
  }

  Future<void> _executeMove(CheckerMove move, {bool fromBot = false}) async {
    if (!_engine.applyMove(move)) return;

    if (move.isJump) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    }

    setState(() {
      _lastTarget = math.Point<int>(move.toRow, move.toCol);
      _selectedPiece = _engine.lockedJumpPiece;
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
        _selectedPiece = _engine.lockedJumpPiece;
        _lastTarget = null;
      });
      _saveToCache();
    }
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'chk_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedPiece = null;
      _lastTarget = null;
      _showVictoryOverlay = false;
    });
    _saveToCache();
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.checkers);
    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);
    final isBotThinking =
        _engine.vsBot && !_engine.isFinished && _engine.currentPlayer == 1;

    final allLegal = isBotThinking
        ? const <CheckerMove>[]
        : _engine.legalMovesFor(_engine.currentPlayer);
    final movableOrigins = allLegal
        .map((m) => math.Point<int>(m.fromRow, m.fromCol))
        .toSet();
    final hasMandatoryJump = allLegal.any((m) => m.isJump);
    final selectedMoves = (_selectedPiece != null && !isBotThinking)
        ? _engine.legalMovesForPiece(_selectedPiece!.x, _selectedPiece!.y)
        : const <CheckerMove>[];
    final targetSquares = selectedMoves
        .map((m) => math.Point<int>(m.toRow, m.toCol))
        .toSet();

    final String? status;
    if (_engine.isFinished) {
      status = null;
    } else if (isBotThinking) {
      status = 'Bot (${_difficulty.label}) is planning...';
    } else if (_engine.lockedJumpPiece != null) {
      status = 'MULTI-JUMP! Continue capturing with the glowing piece';
    } else if (hasMandatoryJump) {
      status = 'Capture jump available!';
    } else {
      status = 'Tap a highlighted piece to move';
    }

    final counts = _engine.pieceCounts();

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
      scoreUnit: ' left',
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Checkers match ended in a draw!'
          : '${ArcadeColors.playerName(_engine.winnerIndex!, isBot: _engine.vsBot)} won in ${_engine.moveCount} moves!',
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
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: ArcadeColors.bgBoard,
            borderRadius: BorderRadius.circular(22),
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
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: List<Widget>.generate(CheckersEngine.size, (r) {
                return Expanded(
                  child: Row(
                    children: List<Widget>.generate(CheckersEngine.size, (c) {
                      final isDark = (r + c).isOdd;
                      final pt = math.Point<int>(r, c);
                      final piece = _engine.board[r][c];
                      final isSelected = _selectedPiece == pt;
                      final isTarget = targetSquares.contains(pt);
                      final canSelect = movableOrigins.contains(pt);
                      final wasLastTarget = _lastTarget == pt;

                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: isDark ? () => _handleSquareTap(r, c) : null,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? (isTarget
                                      ? activeColor.withValues(alpha: 0.2)
                                      : wasLastTarget
                                          ? activeColor.withValues(alpha: 0.1)
                                          : const Color(0xFF131D30))
                                  : const Color(0xFF0A0F1B),
                              border: isSelected
                                  ? Border.all(color: Colors.white, width: 2)
                                  : isTarget
                                      ? Border.all(
                                          color: activeColor.withValues(
                                              alpha: 0.8),
                                          width: 1.5,
                                        )
                                      : null,
                            ),
                            child: Center(
                              child: piece != null
                                  ? _CheckerDisc(
                                      piece: piece,
                                      isSelected: isSelected,
                                      isMovable: canSelect,
                                    )
                                  : isTarget
                                      ? FractionallySizedBox(
                                          widthFactor: 0.34,
                                          heightFactor: 0.34,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: activeColor.withValues(
                                                  alpha: 0.72),
                                              boxShadow: <BoxShadow>[
                                                BoxShadow(
                                                  color: activeColor.withValues(
                                                      alpha: 0.45),
                                                  blurRadius: 8,
                                                ),
                                              ],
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

class _CheckerDisc extends StatelessWidget {
  const _CheckerDisc({
    required this.piece,
    required this.isSelected,
    required this.isMovable,
  });

  final CheckerPiece piece;
  final bool isSelected;
  final bool isMovable;

  @override
  Widget build(BuildContext context) {
    final color = ArcadeColors.playerColor(piece.owner);

    return AnimatedScale(
      scale: isSelected ? 1.09 : 1.0,
      duration: const Duration(milliseconds: 140),
      child: FractionallySizedBox(
        widthFactor: 0.78,
        heightFactor: 0.78,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.3, -0.3),
              colors: <Color>[
                Colors.white.withValues(alpha: 0.65),
                color,
                Color.lerp(color, Colors.black, 0.38)!,
              ],
              stops: const <double>[0.0, 0.38, 1.0],
            ),
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : isMovable
                      ? Colors.white.withValues(alpha: 0.75)
                      : Colors.white.withValues(alpha: 0.2),
              width: isSelected ? 2.4 : (isMovable ? 1.8 : 1.0),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: color.withValues(
                  alpha: isSelected ? 0.65 : (isMovable ? 0.38 : 0.16),
                ),
                blurRadius: isSelected ? 14 : 6,
              ),
            ],
          ),
          child: piece.isKing
              ? CustomPaint(painter: _KingCrownPainter())
              : Center(
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.38),
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _KingCrownPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.28;
    final crown = Path()
      ..moveTo(c.dx - r * 0.9, c.dy + r * 0.55)
      ..lineTo(c.dx - r * 0.95, c.dy - r * 0.45)
      ..lineTo(c.dx - r * 0.35, c.dy + r * 0.05)
      ..lineTo(c.dx, c.dy - r * 0.78)
      ..lineTo(c.dx + r * 0.35, c.dy + r * 0.05)
      ..lineTo(c.dx + r * 0.95, c.dy - r * 0.45)
      ..lineTo(c.dx + r * 0.9, c.dy + r * 0.55)
      ..close();

    canvas.drawPath(crown, Paint()..color = ArcadeColors.amber);
    canvas.drawPath(
      crown,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
