import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import '../../core/widgets/privacy_curtain.dart';
import 'card_kit.dart';

enum _SelectionZone { waste, tableau, foundation }

class _SolitaireSelection {
  const _SolitaireSelection({
    required this.zone,
    required this.pileIndex,
    required this.cardIndex,
  });

  final _SelectionZone zone;
  final int pileIndex;
  final int cardIndex;
}

class _KlondikeSnapshot {
  const _KlondikeSnapshot({
    required this.tableau,
    required this.stock,
    required this.waste,
    required this.foundations,
    required this.score,
    required this.moveCount,
  });

  final List<List<PlayingCard>> tableau;
  final List<PlayingCard> stock;
  final List<PlayingCard> waste;
  final List<List<PlayingCard>> foundations;
  final int score;
  final int moveCount;
}

/// Complete Klondike Solitaire engine with seeded deals, scoring, and undo.
class KlondikeEngine {
  KlondikeEngine({int? seed}) : seed = seed ?? DateTime.now().millisecondsSinceEpoch {
    deal(this.seed);
  }

  int seed;
  late List<List<PlayingCard>> tableau;
  late List<PlayingCard> stock;
  late List<PlayingCard> waste;
  late List<List<PlayingCard>> foundations;
  int score = 0;
  int moveCount = 0;
  final List<_KlondikeSnapshot> _undoStack = <_KlondikeSnapshot>[];

  bool get canUndo => _undoStack.isNotEmpty;

  int get foundationCount =>
      foundations.fold<int>(0, (sum, pile) => sum + pile.length);

  bool get isSolved => foundationCount == 52;

  bool get canAutoComplete {
    if (isSolved || stock.isNotEmpty || waste.isNotEmpty) return false;
    for (final col in tableau) {
      for (final card in col) {
        if (!card.faceUp) return false;
      }
    }
    return true;
  }

  void deal(int newSeed) {
    seed = newSeed;
    final deck = DeckUtils.standardDeck(math.Random(newSeed), false);
    tableau = List<List<PlayingCard>>.generate(7, (_) => <PlayingCard>[]);
    int cursor = 0;
    for (int col = 0; col < 7; col++) {
      for (int row = 0; row <= col; row++) {
        final card = deck[cursor++];
        tableau[col].add(card.copyWith(faceUp: row == col));
      }
    }
    stock = deck.sublist(cursor).map((c) => c.copyWith(faceUp: false)).toList();
    waste = <PlayingCard>[];
    foundations = List<List<PlayingCard>>.generate(4, (_) => <PlayingCard>[]);
    score = 0;
    moveCount = 0;
    _undoStack.clear();
  }

  void _pushUndo() {
    _undoStack.add(
      _KlondikeSnapshot(
        tableau: tableau.map((c) => List<PlayingCard>.from(c)).toList(),
        stock: List<PlayingCard>.from(stock),
        waste: List<PlayingCard>.from(waste),
        foundations: foundations.map((f) => List<PlayingCard>.from(f)).toList(),
        score: score,
        moveCount: moveCount,
      ),
    );
    if (_undoStack.length > 40) {
      _undoStack.removeAt(0);
    }
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    final snap = _undoStack.removeLast();
    tableau = snap.tableau;
    stock = snap.stock;
    waste = snap.waste;
    foundations = snap.foundations;
    score = snap.score;
    moveCount = snap.moveCount;
    return true;
  }

  bool drawOrRecycle() {
    if (stock.isEmpty && waste.isEmpty) return false;
    _pushUndo();
    if (stock.isNotEmpty) {
      final card = stock.removeLast().copyWith(faceUp: true);
      waste.add(card);
    } else {
      stock = waste.reversed.map((c) => c.copyWith(faceUp: false)).toList();
      waste.clear();
      score = math.max(0, score - 20);
    }
    moveCount++;
    return true;
  }

  bool canMoveToFoundation(PlayingCard card, int fIdx) {
    if (card.suit.index != fIdx) return false;
    final pile = foundations[fIdx];
    if (pile.isEmpty) return card.rank == 1;
    return card.rank == pile.last.rank + 1;
  }

  bool canMoveToTableau(PlayingCard bottomCard, int col) {
    final target = tableau[col];
    if (target.isEmpty) return bottomCard.rank == 13;
    final top = target.last;
    return top.faceUp &&
        top.isRed != bottomCard.isRed &&
        top.rank == bottomCard.rank + 1;
  }

  bool moveWasteToFoundation(int fIdx) {
    if (waste.isEmpty) return false;
    final card = waste.last;
    if (!canMoveToFoundation(card, fIdx)) return false;
    _pushUndo();
    waste.removeLast();
    foundations[fIdx].add(card.copyWith(faceUp: true));
    score += 10;
    moveCount++;
    return true;
  }

  bool moveWasteToTableau(int col) {
    if (waste.isEmpty) return false;
    final card = waste.last;
    if (!canMoveToTableau(card, col)) return false;
    _pushUndo();
    waste.removeLast();
    tableau[col].add(card.copyWith(faceUp: true));
    score += 5;
    moveCount++;
    return true;
  }

  bool moveTableauToFoundation(int col, int fIdx) {
    if (tableau[col].isEmpty) return false;
    final card = tableau[col].last;
    if (!card.faceUp || !canMoveToFoundation(card, fIdx)) return false;
    _pushUndo();
    tableau[col].removeLast();
    foundations[fIdx].add(card.copyWith(faceUp: true));
    score += 10;
    _revealTopIfNeeded(col);
    moveCount++;
    return true;
  }

  bool moveTableauRunToTableau(int fromCol, int startIdx, int toCol) {
    if (fromCol == toCol) return false;
    final source = tableau[fromCol];
    if (startIdx < 0 || startIdx >= source.length) return false;
    final bottom = source[startIdx];
    if (!bottom.faceUp || !canMoveToTableau(bottom, toCol)) return false;

    _pushUndo();
    final moving = source.sublist(startIdx);
    source.removeRange(startIdx, source.length);
    tableau[toCol].addAll(moving);
    _revealTopIfNeeded(fromCol);
    moveCount++;
    return true;
  }

  bool moveFoundationToTableau(int fIdx, int toCol) {
    final pile = foundations[fIdx];
    if (pile.isEmpty) return false;
    final card = pile.last;
    if (!canMoveToTableau(card, toCol)) return false;
    _pushUndo();
    pile.removeLast();
    tableau[toCol].add(card.copyWith(faceUp: true));
    score = math.max(0, score - 15);
    moveCount++;
    return true;
  }

  bool autoMoveWasteToFoundation() {
    if (waste.isEmpty) return false;
    return moveWasteToFoundation(waste.last.suit.index);
  }

  bool autoMoveTableauToFoundation(int col) {
    if (tableau[col].isEmpty) return false;
    return moveTableauToFoundation(col, tableau[col].last.suit.index);
  }

  bool stepAutoComplete() {
    if (!canAutoComplete) return false;
    int bestRank = 99;
    int bestCol = -1;
    for (int c = 0; c < 7; c++) {
      if (tableau[c].isEmpty) continue;
      final top = tableau[c].last;
      if (canMoveToFoundation(top, top.suit.index) && top.rank < bestRank) {
        bestRank = top.rank;
        bestCol = c;
      }
    }
    if (bestCol == -1) return false;
    return moveTableauToFoundation(bestCol, tableau[bestCol].last.suit.index);
  }

  void _revealTopIfNeeded(int col) {
    if (tableau[col].isNotEmpty && !tableau[col].last.faceUp) {
      tableau[col][tableau[col].length - 1] =
          tableau[col].last.copyWith(faceUp: true);
      score += 5;
    }
  }
}

/// Klondike Solitaire screen supporting vs Bot targets and Pass & Play seeded races.
class SolitaireScreen extends StatefulWidget {
  const SolitaireScreen({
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
  State<SolitaireScreen> createState() => _SolitaireScreenState();
}

class _SolitaireScreenState extends State<SolitaireScreen> {
  late KlondikeEngine _engine;
  late int _dealSeed;
  late String _sessionId;
  _SolitaireSelection? _selection;

  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _activePlayer = 0; // 0 = P1, 1 = P2 in Pass & Play
  final List<int> _roundScores = <int>[0, 0];
  int _elapsedSeconds = 0;
  int _roundSeconds = 0;
  int _totalMoveCount = 0;

  // Bot simulation target & pacing
  int _botTargetScore = 380;
  double _botProgressScore = 0;

  bool _awaitingCurtain = false;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String? _statusMessage;

  Timer? _clockTimer;
  Timer? _autoCompleteTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.solitaire);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _autoCompleteTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty =
        cfg?.difficulty ?? widget.cache.difficultyFor(GameId.solitaire);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;

    _dealSeed = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
    _engine = KlondikeEngine(seed: _dealSeed);
    _sessionId = 'sol_${DateTime.now().millisecondsSinceEpoch}';
    _selection = null;
    _activePlayer = 0;
    _roundScores[0] = 0;
    _roundScores[1] = 0;
    _elapsedSeconds = 0;
    _roundSeconds = 0;
    _totalMoveCount = 0;
    _awaitingCurtain = false;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _statusMessage = null;
    _configureBotTarget();
    _startClock();
  }

  void _configureBotTarget() {
    final rng = math.Random(_dealSeed ^ _difficulty.index);
    switch (_difficulty) {
      case BotDifficulty.easy:
        _botTargetScore = 190 + rng.nextInt(90); // 190..279
      case BotDifficulty.hard:
        _botTargetScore = 340 + rng.nextInt(120); // 340..459
      case BotDifficulty.superHard:
        _botTargetScore = 520 + rng.nextInt(150); // 520..669
    }
    _botProgressScore = 0;
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished || _awaitingCurtain) return;
      setState(() {
        _elapsedSeconds++;
        _roundSeconds++;
        if (_vsBot && _botProgressScore < _botTargetScore) {
          final double rate;
          switch (_difficulty) {
            case BotDifficulty.easy:
              rate = 3.2;
            case BotDifficulty.hard:
              rate = 5.4;
            case BotDifficulty.superHard:
              rate = 7.8;
          }
          _botProgressScore = math.min(
            _botTargetScore.toDouble(),
            _botProgressScore + rate,
          );
          _roundScores[1] = _botProgressScore.round();
        }
      });
    });
  }

  void _restart({bool? nextVsBot}) {
    _autoCompleteTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _dealSeed = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
      _engine = KlondikeEngine(seed: _dealSeed);
      _sessionId = 'sol_${DateTime.now().millisecondsSinceEpoch}';
      _selection = null;
      _activePlayer = 0;
      _roundScores[0] = 0;
      _roundScores[1] = 0;
      _elapsedSeconds = 0;
      _roundSeconds = 0;
      _totalMoveCount = 0;
      _awaitingCurtain = false;
      _isFinished = false;
      _winnerIndex = null;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _statusMessage = null;
      _configureBotTarget();
    });
    _startClock();
  }

  int _computeFinalRoundScore() {
    if (_engine.isSolved) {
      final timeBonus = math.max(0, 200 - _roundSeconds);
      return _engine.score + 150 + timeBonus;
    }
    return _engine.score;
  }

  void _syncLiveScore() {
    _roundScores[_activePlayer] = _engine.score;
  }

  void _onBoardChanged({required bool scored}) {
    _syncLiveScore();
    _totalMoveCount++;
    if (scored) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    }

    if (_engine.isSolved) {
      _autoCompleteTimer?.cancel();
      _finishCurrentPlayerRound();
    }
  }

  void _finishCurrentPlayerRound() {
    final finalRound = _computeFinalRoundScore();
    _roundScores[_activePlayer] = finalRound;

    if (_vsBot) {
      // Bot completes its simulated run when human finishes or solves
      final botFinal = math.max(_roundScores[1], _botTargetScore);
      _roundScores[1] = botFinal;
      _concludeMatch();
      return;
    }

    if (_activePlayer == 0) {
      setState(() {
        _activePlayer = 1;
        _awaitingCurtain = true;
        _selection = null;
        _statusMessage = 'P1 locked in $finalRound pts!';
      });
    } else {
      _concludeMatch();
    }
  }

  Future<void> _concludeMatch() async {
    _autoCompleteTimer?.cancel();
    final p0 = _roundScores[0];
    final p1 = _roundScores[1];
    final int? winner = p0 == p1 ? null : (p0 > p1 ? 0 : 1);

    setState(() {
      _isFinished = true;
      _winnerIndex = winner;
      _showVictoryOverlay = true;
    });

    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && winner != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.solitaire,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: math.max(1, _totalMoveCount),
      scores: List<int>.from(_roundScores),
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isNewHigh;
    });
  }

  void _startAutoComplete() {
    if (!_engine.canAutoComplete || _isFinished) return;
    _autoCompleteTimer?.cancel();
    _autoCompleteTimer =
        Timer.periodic(const Duration(milliseconds: 90), (timer) {
      if (!mounted || _isFinished) {
        timer.cancel();
        return;
      }
      final moved = _engine.stepAutoComplete();
      if (!moved) {
        timer.cancel();
        return;
      }
      setState(() {
        _selection = null;
        _onBoardChanged(scored: true);
      });
    });
  }

  void _onRevealNextPlayer() {
    setState(() {
      _engine.deal(_dealSeed);
      _roundSeconds = 0;
      _roundScores[1] = 0;
      _awaitingCurtain = false;
      _selection = null;
      _statusMessage = 'Beat P1 score: ${_roundScores[0]} pts';
    });
  }

  void _handleStockTap() {
    if (_isFinished || _awaitingCurtain) return;
    setState(() {
      _selection = null;
      if (_engine.drawOrRecycle()) {
        _totalMoveCount++;
        _syncLiveScore();
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
      }
    });
  }

  void _handleWasteTap() {
    if (_isFinished || _awaitingCurtain || _engine.waste.isEmpty) return;
    setState(() {
      if (_selection?.zone == _SelectionZone.waste) {
        _selection = null;
      } else {
        _selection = const _SolitaireSelection(
          zone: _SelectionZone.waste,
          pileIndex: 0,
          cardIndex: 0,
        );
      }
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    });
  }

  void _handleWasteDoubleTap() {
    if (_isFinished || _awaitingCurtain || _engine.waste.isEmpty) return;
    setState(() {
      _selection = null;
      if (_engine.autoMoveWasteToFoundation()) {
        _onBoardChanged(scored: true);
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
    });
  }

  void _handleFoundationTap(int fIdx) {
    if (_isFinished || _awaitingCurtain) return;
    final sel = _selection;
    if (sel != null) {
      bool moved = false;
      if (sel.zone == _SelectionZone.waste) {
        moved = _engine.moveWasteToFoundation(fIdx);
      } else if (sel.zone == _SelectionZone.tableau &&
          sel.cardIndex == _engine.tableau[sel.pileIndex].length - 1) {
        moved = _engine.moveTableauToFoundation(sel.pileIndex, fIdx);
      }
      setState(() {
        _selection = null;
        if (moved) {
          _onBoardChanged(scored: true);
        } else {
          ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        }
      });
      return;
    }

    if (_engine.foundations[fIdx].isNotEmpty) {
      setState(() {
        _selection = _SolitaireSelection(
          zone: _SelectionZone.foundation,
          pileIndex: fIdx,
          cardIndex: _engine.foundations[fIdx].length - 1,
        );
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      });
    }
  }

  void _handleTableauTap(int col, int cardIdx) {
    if (_isFinished || _awaitingCurtain) return;
    final pile = _engine.tableau[col];
    final sel = _selection;

    if (sel != null) {
      if (sel.zone == _SelectionZone.tableau &&
          sel.pileIndex == col &&
          sel.cardIndex == cardIdx) {
        setState(() => _selection = null);
        return;
      }
      bool moved = false;
      bool scored = false;
      if (sel.zone == _SelectionZone.waste) {
        moved = _engine.moveWasteToTableau(col);
        scored = moved;
      } else if (sel.zone == _SelectionZone.tableau) {
        final prevHidden = _engine.tableau[sel.pileIndex].length > 1 &&
            sel.cardIndex > 0 &&
            !_engine.tableau[sel.pileIndex][sel.cardIndex - 1].faceUp;
        moved = _engine.moveTableauRunToTableau(sel.pileIndex, sel.cardIndex, col);
        scored = moved && prevHidden;
      } else if (sel.zone == _SelectionZone.foundation) {
        moved = _engine.moveFoundationToTableau(sel.pileIndex, col);
      }

      if (moved) {
        setState(() {
          _selection = null;
          _onBoardChanged(scored: scored);
        });
        return;
      }
    }

    if (pile.isNotEmpty && cardIdx >= 0 && cardIdx < pile.length) {
      if (!pile[cardIdx].faceUp) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        return;
      }
      setState(() {
        _selection = _SolitaireSelection(
          zone: _SelectionZone.tableau,
          pileIndex: col,
          cardIndex: cardIdx,
        );
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      });
    } else {
      setState(() => _selection = null);
    }
  }

  void _handleTableauDoubleTap(int col, int cardIdx) {
    if (_isFinished || _awaitingCurtain) return;
    final pile = _engine.tableau[col];
    if (pile.isEmpty || cardIdx != pile.length - 1) return;
    setState(() {
      _selection = null;
      if (_engine.autoMoveTableauToFoundation(col)) {
        _onBoardChanged(scored: true);
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      }
    });
  }

  void _handleUndo() {
    if (_isFinished || _awaitingCurtain || !_engine.canUndo) return;
    setState(() {
      _selection = null;
      _engine.undo();
      _syncLiveScore();
    });
  }

  String _playerName(int idx) {
    if (_vsBot && idx == 1) return 'Bot (${_difficulty.label})';
    if (idx < _playerNames.length && _playerNames[idx].trim().isNotEmpty) {
      return _playerNames[idx].trim();
    }
    return 'Player ${idx + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.solitaire);
    final activeColor = ArcadeColors.playerColor(_activePlayer);
    final String banner = _isFinished
        ? 'Match complete'
        : _awaitingCurtain
            ? 'Pass device to ${_playerName(1)}'
            : _statusMessage ??
                (_vsBot
                    ? '${_engine.foundationCount}/52 in foundations · Bot target ~$_botTargetScore'
                    : '${_playerName(_activePlayer)}: ${_engine.foundationCount}/52 in foundations');

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _roundScores,
      scoreUnit: ' pts',
      statusBanner: banner,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      victorySummary: _winnerIndex == null
          ? 'Tied at ${_roundScores[0]} pts on the same deal!'
          : '${_playerName(_winnerIndex!)} wins ${_roundScores[_winnerIndex!]} to ${_roundScores[1 - _winnerIndex!]} pts!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      elapsedSeconds: _elapsedSeconds,
      moveCount: _totalMoveCount,
      hapticsEnabled: widget.cache.hapticsEnabled,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _restart(),
      onUndo: _engine.canUndo && !_awaitingCurtain ? _handleUndo : null,
      extraControl: _isFinished || _awaitingCurtain
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_engine.canAutoComplete)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ArcadeButton(
                      label: 'AUTO-SOLVE',
                      icon: Icons.bolt_rounded,
                      color: ArcadeColors.emerald,
                      compact: true,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: _startAutoComplete,
                    ),
                  ),
                ArcadeButton(
                  label: _vsBot || _activePlayer == 1 ? 'FINISH' : 'END P1',
                  icon: Icons.flag_rounded,
                  color: ArcadeColors.amber,
                  outlined: true,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: _finishCurrentPlayerRound,
                ),
              ],
            ),
      board: _awaitingCurtain
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: PassDeviceCurtain(
                  playerName: _playerName(1),
                  playerColor: ArcadeColors.playerColor(1),
                  prompt:
                      '${_playerName(0)} scored ${_roundScores[0]} pts. Ready to play the exact same deal?',
                  buttonLabel: 'START ${_playerName(1).toUpperCase()}',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: _onRevealNextPlayer,
                ),
              ),
            )
          : Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: ArcadeColors.bgBoard,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: activeColor.withValues(alpha: 0.45),
                  width: 1.8,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const colGap = 4.0;
                  final cardW = ((constraints.maxWidth - colGap * 6) / 7)
                      .clamp(38.0, 74.0);
                  final cardH = (cardW * 1.42).clamp(54.0, 104.0);
                  final faceDownOffset = (cardH * 0.20).clamp(11.0, 18.0);
                  final faceUpOffset = (cardH * 0.31).clamp(18.0, 26.0);

                  return Column(
                    children: <Widget>[
                      _buildTopRow(cardW, cardH),
                      const SizedBox(height: 10),
                      Expanded(
                        child: SingleChildScrollView(
                          child: _buildTableauRow(
                            cardW,
                            cardH,
                            colGap,
                            faceDownOffset,
                            faceUpOffset,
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

  Widget _buildTopRow(double cardW, double cardH) {
    final wasteSelected = _selection?.zone == _SelectionZone.waste;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        // Stock + Waste
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _buildStockSlot(cardW, cardH),
            const SizedBox(width: 6),
            SizedBox(
              width: cardW,
              height: cardH,
              child: _engine.waste.isEmpty
                  ? _EmptyCardSlot(
                      width: cardW,
                      height: cardH,
                      label: 'WASTE',
                      color: ArcadeColors.textMuted,
                    )
                  : PlayingCardView(
                      card: _engine.waste.last,
                      width: cardW,
                      height: cardH,
                      selected: wasteSelected,
                      onTap: _handleWasteTap,
                      onDoubleTap: _handleWasteDoubleTap,
                    ),
            ),
          ],
        ),
        // 4 Suit Foundations
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(4, (fIdx) {
            final pile = _engine.foundations[fIdx];
            final suit = CardSuit.values[fIdx];
            final isSelected = _selection?.zone == _SelectionZone.foundation &&
                _selection?.pileIndex == fIdx;

            bool isValidTarget = false;
            final sel = _selection;
            if (sel != null) {
              if (sel.zone == _SelectionZone.waste && _engine.waste.isNotEmpty) {
                isValidTarget =
                    _engine.canMoveToFoundation(_engine.waste.last, fIdx);
              } else if (sel.zone == _SelectionZone.tableau &&
                  sel.cardIndex == _engine.tableau[sel.pileIndex].length - 1) {
                isValidTarget = _engine.canMoveToFoundation(
                  _engine.tableau[sel.pileIndex].last,
                  fIdx,
                );
              }
            }

            return Padding(
              padding: EdgeInsets.only(left: fIdx == 0 ? 0 : 4),
              child: GestureDetector(
                onTap: () => _handleFoundationTap(fIdx),
                child: pile.isEmpty
                    ? _EmptyCardSlot(
                        width: cardW,
                        height: cardH,
                        label: suit.symbol,
                        color: suit.color,
                        highlighted: isValidTarget,
                      )
                    : PlayingCardView(
                        card: pile.last,
                        width: cardW,
                        height: cardH,
                        selected: isSelected,
                        highlighted: isValidTarget,
                        onTap: () => _handleFoundationTap(fIdx),
                      ),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildStockSlot(double cardW, double cardH) {
    if (_engine.stock.isNotEmpty) {
      return Stack(
        children: <Widget>[
          PlayingCardView(
            card: _engine.stock.last.copyWith(faceUp: false),
            width: cardW,
            height: cardH,
            onTap: _handleStockTap,
          ),
          Positioned(
            right: 3,
            bottom: 3,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgDeep.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '${_engine.stock.length}',
                  style: const TextStyle(
                    color: ArcadeColors.cyan,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: _handleStockTap,
      child: Container(
        width: cardW,
        height: cardH,
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _engine.waste.isNotEmpty
                ? ArcadeColors.cyan.withValues(alpha: 0.55)
                : ArcadeColors.borderSubtle,
          ),
        ),
        child: Icon(
          Icons.refresh_rounded,
          color: _engine.waste.isNotEmpty
              ? ArcadeColors.cyan
              : ArcadeColors.textMuted,
          size: cardW * 0.44,
        ),
      ),
    );
  }

  Widget _buildTableauRow(
    double cardW,
    double cardH,
    double colGap,
    double faceDownOffset,
    double faceUpOffset,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List<Widget>.generate(7, (col) {
        final pile = _engine.tableau[col];
        final sel = _selection;

        bool canDropHere = false;
        if (sel != null) {
          if (sel.zone == _SelectionZone.waste && _engine.waste.isNotEmpty) {
            canDropHere = _engine.canMoveToTableau(_engine.waste.last, col);
          } else if (sel.zone == _SelectionZone.tableau &&
              sel.pileIndex != col) {
            canDropHere = _engine.canMoveToTableau(
              _engine.tableau[sel.pileIndex][sel.cardIndex],
              col,
            );
          } else if (sel.zone == _SelectionZone.foundation &&
              _engine.foundations[sel.pileIndex].isNotEmpty) {
            canDropHere = _engine.canMoveToTableau(
              _engine.foundations[sel.pileIndex].last,
              col,
            );
          }
        }

        if (pile.isEmpty) {
          return GestureDetector(
            onTap: () => _handleTableauTap(col, -1),
            child: _EmptyCardSlot(
              width: cardW,
              height: cardH,
              label: 'K',
              color: ArcadeColors.amber,
              highlighted: canDropHere,
            ),
          );
        }

        double currentTop = 0;
        final offsets = <double>[];
        for (int i = 0; i < pile.length; i++) {
          offsets.add(currentTop);
          if (i < pile.length - 1) {
            currentTop += pile[i].faceUp ? faceUpOffset : faceDownOffset;
          }
        }
        final totalHeight = currentTop + cardH + 6;

        return SizedBox(
          width: cardW,
          height: totalHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: List<Widget>.generate(pile.length, (i) {
              final card = pile[i];
              final isSelected = sel?.zone == _SelectionZone.tableau &&
                  sel?.pileIndex == col &&
                  i >= sel!.cardIndex;
              final isDropTop = canDropHere && i == pile.length - 1;

              return Positioned(
                top: offsets[i],
                left: 0,
                child: PlayingCardView(
                  card: card,
                  width: cardW,
                  height: cardH,
                  selected: isSelected,
                  highlighted: isDropTop,
                  onTap: () => _handleTableauTap(col, i),
                  onDoubleTap: () => _handleTableauDoubleTap(col, i),
                ),
              );
            }),
          ),
        );
      }),
    );
  }
}

class _EmptyCardSlot extends StatelessWidget {
  const _EmptyCardSlot({
    required this.width,
    required this.height,
    required this.label,
    required this.color,
    this.highlighted = false,
  });

  final double width;
  final double height;
  final String label;
  final Color color;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted
            ? ArcadeColors.emerald.withValues(alpha: 0.14)
            : ArcadeColors.bgElevated.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(width < 46 ? 7 : 10),
        border: Border.all(
          color: highlighted
              ? ArcadeColors.emerald
              : color.withValues(alpha: 0.28),
          width: highlighted ? 1.8 : 1.0,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: highlighted
              ? ArcadeColors.emerald
              : color.withValues(alpha: 0.52),
          fontSize: label.length > 2 ? 9 : (width * 0.34).clamp(11.0, 20.0),
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
