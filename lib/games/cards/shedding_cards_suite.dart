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

// ============================================================================
// 1. CRAZY EIGHTS
// ============================================================================

class CrazyEightsBotAction {
  const CrazyEightsBotAction({
    this.card,
    this.chosenSuit,
    this.draw = false,
    this.pass = false,
  });

  final PlayingCard? card;
  final CardSuit? chosenSuit;
  final bool draw;
  final bool pass;
}

/// Complete Crazy Eights engine with suit-counting 3-tier AI.
class CrazyEightsEngine {
  CrazyEightsEngine({required int playerCount, int? seed})
      : _rng = math.Random(seed) {
    reset(playerCount: playerCount);
  }

  final math.Random _rng;
  late int playerCount;
  late List<List<PlayingCard>> hands;
  late List<PlayingCard> stock;
  late List<PlayingCard> discardPile;
  late CardSuit activeSuit;
  int currentPlayer = 0;
  bool hasDrawnThisTurn = false;
  bool pendingSuitSelection = false;
  bool isFinished = false;
  int? winnerIndex;
  int moveCount = 0;
  late List<int> scores;

  // Suit-counting memory for Super Hard AI
  late List<Set<CardSuit>> suspectedVoidSuits;

  PlayingCard get topDiscard => discardPile.last;

  void reset({int? playerCount}) {
    this.playerCount = (playerCount ?? this.playerCount).clamp(2, 4);
    final deck = DeckUtils.standardDeck(_rng, true);
    hands = List<List<PlayingCard>>.generate(
      this.playerCount,
      (_) => <PlayingCard>[],
    );
    const initialCards = 7;
    int cursor = 0;
    for (int c = 0; c < initialCards; c++) {
      for (int p = 0; p < this.playerCount; p++) {
        hands[p].add(deck[cursor++]);
      }
    }
    for (int p = 0; p < this.playerCount; p++) {
      hands[p] = DeckUtils.sortBySuitAndRank(hands[p]);
    }

    // Pick non-8 starter discard
    int starterIdx = cursor;
    while (starterIdx < deck.length && deck[starterIdx].rank == 8) {
      starterIdx++;
    }
    if (starterIdx >= deck.length) starterIdx = cursor;
    final starter = deck[starterIdx];
    final remaining = <PlayingCard>[];
    for (int i = cursor; i < deck.length; i++) {
      if (i != starterIdx) remaining.add(deck[i].copyWith(faceUp: false));
    }
    stock = remaining;
    discardPile = <PlayingCard>[starter.copyWith(faceUp: true)];
    activeSuit = starter.suit;
    currentPlayer = 0;
    hasDrawnThisTurn = false;
    pendingSuitSelection = false;
    isFinished = false;
    winnerIndex = null;
    moveCount = 0;
    scores = List<int>.filled(this.playerCount, 0);
    suspectedVoidSuits = List<Set<CardSuit>>.generate(
      this.playerCount,
      (_) => <CardSuit>{},
    );
  }

  bool isCardPlayable(PlayingCard card) {
    if (card.rank == 8) return true;
    return card.suit == activeSuit || card.rank == topDiscard.rank;
  }

  List<PlayingCard> playableCardsFor(int player) {
    return hands[player].where(isCardPlayable).toList();
  }

  bool playCard(int player, PlayingCard card, {CardSuit? chosenSuit}) {
    if (isFinished || player != currentPlayer || pendingSuitSelection) {
      return false;
    }
    if (!isCardPlayable(card)) return false;
    final idx = hands[player].indexOf(card);
    if (idx == -1) return false;

    hands[player].removeAt(idx);
    discardPile.add(card.copyWith(faceUp: true));
    scores[player] += 10;
    moveCount++;

    // Player had this suit, so clear void suspicion on that suit
    suspectedVoidSuits[player].remove(card.suit);

    if (hands[player].isEmpty) {
      _finishWithWinner(player);
      return true;
    }

    if (card.rank == 8) {
      if (chosenSuit != null) {
        activeSuit = chosenSuit;
        _advanceTurn();
      } else {
        pendingSuitSelection = true;
      }
      return true;
    }

    activeSuit = card.suit;
    _advanceTurn();
    return true;
  }

  bool selectWildSuit(CardSuit suit) {
    if (!pendingSuitSelection || isFinished) return false;
    activeSuit = suit;
    pendingSuitSelection = false;
    _advanceTurn();
    return true;
  }

  bool drawCard(int player) {
    if (isFinished ||
        player != currentPlayer ||
        hasDrawnThisTurn ||
        pendingSuitSelection) {
      return false;
    }
    // Player couldn't match activeSuit cleanly, note for AI suit-counting
    suspectedVoidSuits[player].add(activeSuit);

    if (stock.isEmpty) {
      _recycleDiscardIntoStock();
    }
    if (stock.isEmpty) {
      hasDrawnThisTurn = true;
      return false;
    }
    final drawn = stock.removeLast().copyWith(faceUp: true);
    hands[player].add(drawn);
    hands[player] = DeckUtils.sortBySuitAndRank(hands[player]);
    hasDrawnThisTurn = true;
    moveCount++;
    return true;
  }

  bool passTurn(int player) {
    if (isFinished ||
        player != currentPlayer ||
        !hasDrawnThisTurn ||
        pendingSuitSelection) {
      return false;
    }
    moveCount++;
    _advanceTurn();
    return true;
  }

  void _recycleDiscardIntoStock() {
    if (discardPile.length <= 1) return;
    final top = discardPile.removeLast();
    stock = discardPile.map((c) => c.copyWith(faceUp: false)).toList()
      ..shuffle(_rng);
    discardPile = <PlayingCard>[top];
  }

  void _advanceTurn() {
    hasDrawnThisTurn = false;
    currentPlayer = (currentPlayer + 1) % playerCount;
  }

  void _finishWithWinner(int winner) {
    isFinished = true;
    winnerIndex = winner;
    pendingSuitSelection = false;
    int bonus = 25;
    for (int p = 0; p < playerCount; p++) {
      if (p == winner) continue;
      for (final card in hands[p]) {
        if (card.rank == 8) {
          bonus += 50;
        } else if (card.rank >= 10) {
          bonus += 10;
        } else {
          bonus += card.rank;
        }
      }
    }
    scores[winner] += bonus;
  }

  CrazyEightsBotAction chooseBotAction(int player, BotDifficulty difficulty) {
    final playable = playableCardsFor(player);
    if (playable.isEmpty) {
      if (!hasDrawnThisTurn && (stock.isNotEmpty || discardPile.length > 1)) {
        return const CrazyEightsBotAction(draw: true);
      }
      return const CrazyEightsBotAction(pass: true);
    }

    if (difficulty == BotDifficulty.easy) {
      final pick = playable[_rng.nextInt(playable.length)];
      final suit = pick.rank == 8
          ? CardSuit.values[_rng.nextInt(CardSuit.values.length)]
          : null;
      return CrazyEightsBotAction(card: pick, chosenSuit: suit);
    }

    final hand = hands[player];
    final suitCounts = <CardSuit, int>{
      for (final s in CardSuit.values) s: 0,
    };
    for (final c in hand) {
      if (c.rank != 8) {
        suitCounts[c.suit] = (suitCounts[c.suit] ?? 0) + 1;
      }
    }

    final nonEights = playable.where((c) => c.rank != 8).toList();
    if (nonEights.isEmpty) {
      final bestSuit = _bestSuitForWild(player, suitCounts, difficulty);
      return CrazyEightsBotAction(card: playable.first, chosenSuit: bestSuit);
    }

    if (difficulty == BotDifficulty.hard) {
      nonEights.sort((a, b) {
        final cntCmp = (suitCounts[b.suit] ?? 0).compareTo(suitCounts[a.suit] ?? 0);
        if (cntCmp != 0) return cntCmp;
        return _cardPointValue(b).compareTo(_cardPointValue(a));
      });
      return CrazyEightsBotAction(card: nonEights.first);
    }

    // Super Hard: count seen suits + target next player's void suits + shed high points
    final seenBySuit = <CardSuit, int>{
      for (final s in CardSuit.values) s: 0,
    };
    for (final c in discardPile) {
      seenBySuit[c.suit] = (seenBySuit[c.suit] ?? 0) + 1;
    }
    for (final c in hand) {
      seenBySuit[c.suit] = (seenBySuit[c.suit] ?? 0) + 1;
    }

    final nextPlayer = (player + 1) % playerCount;
    final nextPlayerLow = hands[nextPlayer].length <= 2;

    if (nextPlayerLow && playable.any((c) => c.rank == 8)) {
      // If next player is about to go out, see if an 8 forces a void suit
      for (final s in CardSuit.values) {
        if (suspectedVoidSuits[nextPlayer].contains(s)) {
          final eight = playable.firstWhere((c) => c.rank == 8);
          return CrazyEightsBotAction(card: eight, chosenSuit: s);
        }
      }
    }

    nonEights.sort((a, b) {
      final scoreB = _superHardCardScore(
        b,
        suitCounts,
        seenBySuit,
        nextPlayer,
        nextPlayerLow,
      );
      final scoreA = _superHardCardScore(
        a,
        suitCounts,
        seenBySuit,
        nextPlayer,
        nextPlayerLow,
      );
      return scoreB.compareTo(scoreA);
    });
    return CrazyEightsBotAction(card: nonEights.first);
  }

  int _superHardCardScore(
    PlayingCard card,
    Map<CardSuit, int> suitCounts,
    Map<CardSuit, int> seenBySuit,
    int nextPlayer,
    bool nextPlayerLow,
  ) {
    int score = _cardPointValue(card) * 2;
    score += (suitCounts[card.suit] ?? 0) * 14;
    // Prefer suits mostly already exhausted outside our hand
    score += (seenBySuit[card.suit] ?? 0) * 3;
    if (suspectedVoidSuits[nextPlayer].contains(card.suit)) {
      score += nextPlayerLow ? 45 : 18;
    }
    return score;
  }

  CardSuit _bestSuitForWild(
    int player,
    Map<CardSuit, int> suitCounts,
    BotDifficulty difficulty,
  ) {
    final nextPlayer = (player + 1) % playerCount;
    CardSuit best = CardSuit.spades;
    int bestScore = -999;
    for (final s in CardSuit.values) {
      int sc = (suitCounts[s] ?? 0) * 10;
      if (difficulty == BotDifficulty.superHard &&
          suspectedVoidSuits[nextPlayer].contains(s)) {
        sc += 18;
      }
      if (sc > bestScore) {
        bestScore = sc;
        best = s;
      }
    }
    return best;
  }

  int _cardPointValue(PlayingCard card) {
    if (card.rank >= 10) return 10;
    return card.rank;
  }
}

/// Crazy Eights screen with 2–4P Pass & Play curtains and suit-counting AI.
class CrazyEightsScreen extends StatefulWidget {
  const CrazyEightsScreen({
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
  State<CrazyEightsScreen> createState() => _CrazyEightsScreenState();
}

class _CrazyEightsScreenState extends State<CrazyEightsScreen> {
  late CrazyEightsEngine _engine;
  late String _sessionId;
  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _elapsedSeconds = 0;
  bool _awaitingCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String? _lastActionNote;

  Timer? _clockTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.crazyEights);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty =
        cfg?.difficulty ?? widget.cache.difficultyFor(GameId.crazyEights);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    final count = (cfg?.playerCount ?? snap?.playerCount ?? (_vsBot ? 3 : 2))
        .clamp(2, 4);

    _engine = CrazyEightsEngine(playerCount: count);
    _sessionId = 'c8_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _awaitingCurtain = !_vsBot;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _lastActionNote = null;
    _startClock();
    _maybeTriggerBotTurn();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _restart({int? playerCount, bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(playerCount: playerCount ?? _engine.playerCount);
      _sessionId = 'c8_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _awaitingCurtain = !_vsBot;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _lastActionNote = null;
    });
    _maybeTriggerBotTurn();
  }

  bool _isHumanSeat(int seat) => !_vsBot || seat == 0;

  String _seatName(int seat) {
    if (_vsBot && seat > 0) {
      return _engine.playerCount <= 2
          ? 'Bot (${_difficulty.label})'
          : 'Bot $seat';
    }
    if (seat < _playerNames.length && _playerNames[seat].trim().isNotEmpty) {
      return _playerNames[seat].trim();
    }
    return 'Player ${seat + 1}';
  }

  void _afterTurnStep({required int prevPlayer}) {
    if (_engine.isFinished) {
      _handleFinish();
      return;
    }
    if (!_vsBot &&
        !_engine.pendingSuitSelection &&
        _engine.currentPlayer != prevPlayer) {
      _awaitingCurtain = true;
    }
    _maybeTriggerBotTurn();
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_engine.isFinished ||
        _awaitingCurtain ||
        _isHumanSeat(_engine.currentPlayer)) {
      return;
    }
    _botTimer = Timer(const Duration(milliseconds: 680), () {
      if (!mounted || _engine.isFinished || _isHumanSeat(_engine.currentPlayer)) {
        return;
      }
      final seat = _engine.currentPlayer;
      final action = _engine.chooseBotAction(seat, _difficulty);
      setState(() {
        if (action.card != null) {
          _engine.playCard(seat, action.card!, chosenSuit: action.chosenSuit);
          _lastActionNote = action.chosenSuit != null
              ? '${_seatName(seat)} played ${action.card!.label} -> ${action.chosenSuit!.symbol}'
              : '${_seatName(seat)} played ${action.card!.label}';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
        } else if (action.draw) {
          _engine.drawCard(seat);
          _lastActionNote = '${_seatName(seat)} drew a card';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        } else {
          _engine.passTurn(seat);
          _lastActionNote = '${_seatName(seat)} passed';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        }
        _afterTurnStep(prevPlayer: seat);
      });
    });
  }

  Future<void> _handleFinish() async {
    _botTimer?.cancel();
    setState(() {
      _showVictoryOverlay = true;
    });
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.crazyEights,
      sessionId: _sessionId,
      playerCount: _engine.playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNewHigh);
  }

  void _onCardTap(PlayingCard card) {
    final seat = _engine.currentPlayer;
    if (_engine.isFinished || _awaitingCurtain || !_isHumanSeat(seat)) return;
    if (_engine.pendingSuitSelection) return;
    if (!_engine.isCardPlayable(card)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }

    setState(() {
      _engine.playCard(seat, card);
      _lastActionNote = card.rank == 8
          ? '${_seatName(seat)} played Wild 8 — choose a suit!'
          : '${_seatName(seat)} played ${card.label}';
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        card.rank == 8 ? ArcadeSfx.score : ArcadeSfx.move,
      );
      if (!_engine.pendingSuitSelection) {
        _afterTurnStep(prevPlayer: seat);
      }
    });
  }

  void _onPickWildSuit(CardSuit suit) {
    if (!_engine.pendingSuitSelection) return;
    final seat = _engine.currentPlayer;
    setState(() {
      _engine.selectWildSuit(suit);
      _lastActionNote = '${_seatName(seat)} set suit to ${suit.label} ${suit.symbol}';
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      _afterTurnStep(prevPlayer: seat);
    });
  }

  void _onDrawTap() {
    final seat = _engine.currentPlayer;
    if (_engine.isFinished ||
        _awaitingCurtain ||
        !_isHumanSeat(seat) ||
        _engine.pendingSuitSelection ||
        _engine.hasDrawnThisTurn) {
      return;
    }
    setState(() {
      final drew = _engine.drawCard(seat);
      _lastActionNote = drew
          ? '${_seatName(seat)} drew a card'
          : 'Stock empty — tap Pass';
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    });
  }

  void _onPassTap() {
    final seat = _engine.currentPlayer;
    if (_engine.isFinished ||
        _awaitingCurtain ||
        !_isHumanSeat(seat) ||
        !_engine.hasDrawnThisTurn) {
      return;
    }
    setState(() {
      _engine.passTurn(seat);
      _lastActionNote = '${_seatName(seat)} passed';
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      _afterTurnStep(prevPlayer: seat);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.crazyEights);
    final activeSeat = _engine.currentPlayer;
    final activeColor = ArcadeColors.playerColor(activeSeat);
    final viewSeat = _vsBot ? 0 : activeSeat;
    final visibleHand = _engine.hands[viewSeat];

    final String banner;
    if (_engine.isFinished) {
      banner = '${_seatName(_engine.winnerIndex!)} emptied their hand!';
    } else if (_engine.pendingSuitSelection) {
      banner = 'Wild 8! Pick the next active suit';
    } else if (_vsBot && activeSeat != 0) {
      banner = '${_seatName(activeSeat)} is thinking...';
    } else {
      banner = _lastActionNote ??
          'Match ${_engine.activeSuit.symbol} ${_engine.activeSuit.label} or ${_engine.topDiscard.rankLabel} (8 is wild)';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restart(playerCount: c),
      activePlayer: activeSeat,
      playerCount: _engine.playerCount,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: banner,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Round complete!'
          : '${_seatName(_engine.winnerIndex!)} went out first for ${_engine.scores[_engine.winnerIndex!]} pts!',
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
      extraControl: _vsBot
          ? _SeatCountPill(
              current: _engine.playerCount,
              accent: meta.accentColor,
              onChanged: (c) => _restart(playerCount: c),
            )
          : null,
      board: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: activeColor.withValues(alpha: 0.45),
            width: 1.8,
          ),
        ),
        child: _awaitingCurtain
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: PassDeviceCurtain(
                    playerName: _seatName(activeSeat),
                    playerColor: activeColor,
                    prompt:
                        '${_engine.hands[activeSeat].length} cards in hand · Active suit: ${_engine.activeSuit.symbol} ${_engine.activeSuit.label}',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onReveal: () => setState(() => _awaitingCurtain = false),
                  ),
                ),
              )
            : Column(
                children: <Widget>[
                  // Seat card count chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: List<Widget>.generate(_engine.playerCount, (i) {
                      final color = ArcadeColors.playerColor(i);
                      final isCurrent = i == activeSeat;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? color.withValues(alpha: 0.18)
                              : ArcadeColors.bgSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCurrent ? color : ArcadeColors.borderSubtle,
                          ),
                        ),
                        child: Text(
                          '${_seatName(i)}: ${_engine.hands[i].length} cards',
                          style: TextStyle(
                            color: isCurrent ? color : ArcadeColors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  // Center Stock + Discard + Active Suit Indicator
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                PlayingCardView(
                                  card: const PlayingCard(
                                    suit: CardSuit.spades,
                                    rank: 1,
                                    faceUp: false,
                                  ),
                                  width: 72,
                                  height: 102,
                                  highlighted: _isHumanSeat(activeSeat) &&
                                      !_engine.hasDrawnThisTurn &&
                                      !_engine.pendingSuitSelection,
                                  onTap: _onDrawTap,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'STOCK (${_engine.stock.length})',
                                  style: const TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 20),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                PlayingCardView(
                                  card: _engine.topDiscard,
                                  width: 76,
                                  height: 108,
                                  accentColor: _engine.activeSuit.color,
                                  highlighted: true,
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _engine.activeSuit.color
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: _engine.activeSuit.color
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: Text(
                                    'SUIT: ${_engine.activeSuit.symbol} ${_engine.activeSuit.label.toUpperCase()}',
                                    style: TextStyle(
                                      color: _engine.activeSuit.color,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_engine.pendingSuitSelection &&
                      _isHumanSeat(activeSeat)) ...<Widget>[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: ArcadeColors.bgSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: ArcadeColors.amber),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          const Text(
                            'CHOOSE SUIT:',
                            style: TextStyle(
                              color: ArcadeColors.amber,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          ...CardSuit.values.map((suit) {
                            return ArcadeButton(
                              label: '${suit.symbol} ${suit.label}',
                              color: suit.color,
                              compact: true,
                              outlined: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: () => _onPickWildSuit(suit),
                            );
                          }),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  // Action controls for human
                  if (_isHumanSeat(activeSeat) &&
                      !_engine.pendingSuitSelection &&
                      !_engine.isFinished)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (!_engine.hasDrawnThisTurn)
                            ArcadeButton(
                              label: 'DRAW CARD',
                              icon: Icons.style_rounded,
                              color: ArcadeColors.cyan,
                              outlined: true,
                              compact: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: _onDrawTap,
                            )
                          else
                            ArcadeButton(
                              label: 'PASS TURN',
                              icon: Icons.skip_next_rounded,
                              color: ArcadeColors.amber,
                              compact: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: _onPassTap,
                            ),
                        ],
                      ),
                    ),
                  // Active player hand
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_seatName(viewSeat).toUpperCase()} HAND (${visibleHand.length})',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 98,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List<Widget>.generate(visibleHand.length, (i) {
                          final card = visibleHand[i];
                          final canPlay = _isHumanSeat(activeSeat) &&
                              viewSeat == activeSeat &&
                              !_engine.pendingSuitSelection &&
                              _engine.isCardPlayable(card);
                          return Padding(
                            padding: EdgeInsets.only(
                              right: i < visibleHand.length - 1 ? 6 : 0,
                            ),
                            child: PlayingCardView(
                              card: card,
                              width: 58,
                              height: 84,
                              highlighted: canPlay,
                              dimmed: _isHumanSeat(activeSeat) &&
                                  !_engine.pendingSuitSelection &&
                                  !canPlay,
                              onTap: () => _onCardTap(card),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ============================================================================
// 2. PRESIDENT (CLIMBING)
// ============================================================================

class PresidentMove {
  const PresidentMove({required this.cards, this.pass = false});
  final List<PlayingCard> cards;
  final bool pass;
}

/// President (climbing) card engine with singles/pairs/triples and 2s highest.
class PresidentEngine {
  PresidentEngine({required int playerCount, int? seed})
      : _rng = math.Random(seed) {
    reset(playerCount: playerCount);
  }

  final math.Random _rng;
  late int playerCount;
  late List<List<PlayingCard>> hands;
  List<PlayingCard> tableCards = <PlayingCard>[];
  int? lastPlaySeat;
  final Set<int> passedSeats = <int>{};
  int currentPlayer = 0;
  bool isFinished = false;
  int? winnerIndex;
  int moveCount = 0;
  late List<int> scores;

  static int rankStrength(int rank) {
    if (rank == 2) return 15;
    if (rank == 1) return 14;
    return rank; // 3..13
  }

  void reset({int? playerCount}) {
    this.playerCount = (playerCount ?? this.playerCount).clamp(2, 4);
    final deck = DeckUtils.standardDeck(_rng, true);
    hands = List<List<PlayingCard>>.generate(
      this.playerCount,
      (_) => <PlayingCard>[],
    );
    const handSize = 13;
    int cursor = 0;
    for (int c = 0; c < handSize; c++) {
      for (int p = 0; p < this.playerCount; p++) {
        hands[p].add(deck[cursor++]);
      }
    }
    for (int p = 0; p < this.playerCount; p++) {
      hands[p] = DeckUtils.sortByRank(hands[p], twoHigh: true);
    }
    tableCards = <PlayingCard>[];
    lastPlaySeat = null;
    passedSeats.clear();
    currentPlayer = 0;
    isFinished = false;
    winnerIndex = null;
    moveCount = 0;
    scores = List<int>.filled(this.playerCount, 0);
  }

  bool canPlayCards(int player, List<PlayingCard> selected) {
    if (isFinished || player != currentPlayer) return false;
    if (selected.isEmpty || selected.length > 3) return false;
    final rank = selected.first.rank;
    if (!selected.every((c) => c.rank == rank)) return false;
    for (final c in selected) {
      if (!hands[player].contains(c)) return false;
    }
    if (tableCards.isEmpty) return true;
    if (selected.length != tableCards.length) return false;
    return rankStrength(rank) > rankStrength(tableCards.first.rank);
  }

  bool get canPass =>
      !isFinished && tableCards.isNotEmpty && lastPlaySeat != currentPlayer;

  bool playCards(int player, List<PlayingCard> selected) {
    if (!canPlayCards(player, selected)) return false;
    for (final c in selected) {
      hands[player].remove(c);
    }
    tableCards = List<PlayingCard>.from(selected);
    lastPlaySeat = player;
    passedSeats.clear();
    scores[player] += selected.length * 10;
    moveCount++;

    if (hands[player].isEmpty) {
      isFinished = true;
      winnerIndex = player;
      int bonus = 50;
      for (int p = 0; p < playerCount; p++) {
        if (p != player) bonus += hands[p].length * 5;
      }
      scores[player] += bonus;
      return true;
    }

    _advanceTurn();
    return true;
  }

  bool pass(int player) {
    if (isFinished || player != currentPlayer || !canPass) return false;
    passedSeats.add(player);
    moveCount++;

    // Check if everyone except lastPlaySeat has passed
    final activeOthers = <int>[];
    for (int p = 0; p < playerCount; p++) {
      if (p != lastPlaySeat && hands[p].isNotEmpty) {
        activeOthers.add(p);
      }
    }
    if (activeOthers.every(passedSeats.contains)) {
      tableCards.clear();
      passedSeats.clear();
      currentPlayer = lastPlaySeat!;
      lastPlaySeat = null;
      return true;
    }

    _advanceTurn();
    return true;
  }

  void _advanceTurn() {
    for (int step = 1; step <= playerCount; step++) {
      final candidate = (currentPlayer + step) % playerCount;
      if (candidate == lastPlaySeat && tableCards.isNotEmpty) {
        // Returned to lastPlaySeat -> clear pile and let them lead
        tableCards.clear();
        passedSeats.clear();
        currentPlayer = candidate;
        lastPlaySeat = null;
        return;
      }
      if (hands[candidate].isNotEmpty && !passedSeats.contains(candidate)) {
        currentPlayer = candidate;
        return;
      }
    }
  }

  List<List<PlayingCard>> legalMovesFor(int player) {
    final grouped = <int, List<PlayingCard>>{};
    for (final c in hands[player]) {
      grouped.putIfAbsent(c.rank, () => <PlayingCard>[]).add(c);
    }
    final ranks = grouped.keys.toList()
      ..sort((a, b) => rankStrength(a).compareTo(rankStrength(b)));

    final moves = <List<PlayingCard>>[];
    if (tableCards.isEmpty) {
      for (final r in ranks) {
        final cards = grouped[r]!;
        for (int len = 1; len <= math.min(3, cards.length); len++) {
          moves.add(cards.sublist(0, len));
        }
      }
      return moves;
    }

    final reqCount = tableCards.length;
    final minStrength = rankStrength(tableCards.first.rank);
    for (final r in ranks) {
      if (rankStrength(r) <= minStrength) continue;
      final cards = grouped[r]!;
      if (cards.length >= reqCount) {
        moves.add(cards.sublist(0, reqCount));
      }
    }
    return moves;
  }

  PresidentMove chooseBotMove(int player, BotDifficulty difficulty) {
    final legal = legalMovesFor(player);
    if (legal.isEmpty) {
      return const PresidentMove(cards: <PlayingCard>[], pass: true);
    }

    if (difficulty == BotDifficulty.easy) {
      if (canPass && _rng.nextDouble() < 0.18) {
        return const PresidentMove(cards: <PlayingCard>[], pass: true);
      }
      return PresidentMove(cards: legal[_rng.nextInt(legal.length)]);
    }

    final grouped = <int, List<PlayingCard>>{};
    for (final c in hands[player]) {
      grouped.putIfAbsent(c.rank, () => <PlayingCard>[]).add(c);
    }

    if (difficulty == BotDifficulty.hard) {
      if (tableCards.isEmpty) {
        // Prefer shedding pairs/triples first, avoiding 2s
        legal.sort((a, b) {
          final lenCmp = b.length.compareTo(a.length);
          if (lenCmp != 0) return lenCmp;
          return rankStrength(a.first.rank)
              .compareTo(rankStrength(b.first.rank));
        });
        return PresidentMove(cards: legal.first);
      }
      // Follow with lowest legal play, preferring exact group matches
      legal.sort((a, b) {
        final exactA = grouped[a.first.rank]!.length == a.length ? 0 : 1;
        final exactB = grouped[b.first.rank]!.length == b.length ? 0 : 1;
        if (exactA != exactB) return exactA.compareTo(exactB);
        return rankStrength(a.first.rank).compareTo(rankStrength(b.first.rank));
      });
      return PresidentMove(cards: legal.first);
    }

    // Super Hard: hand decomposition, opponent danger awareness, conserve 2s/Aces
    bool opponentLow = false;
    for (int p = 0; p < playerCount; p++) {
      if (p != player && hands[p].isNotEmpty && hands[p].length <= 2) {
        opponentLow = true;
        break;
      }
    }

    if (tableCards.isEmpty) {
      // Lead lowest non-2 multi-card group or lowest single
      legal.sort((a, b) {
        final aTwo = a.first.rank == 2 ? 1 : 0;
        final bTwo = b.first.rank == 2 ? 1 : 0;
        if (aTwo != bTwo) return aTwo.compareTo(bTwo);
        final aExact = grouped[a.first.rank]!.length == a.length ? 0 : 1;
        final bExact = grouped[b.first.rank]!.length == b.length ? 0 : 1;
        if (aExact != bExact) return aExact.compareTo(bExact);
        final lenCmp = b.length.compareTo(a.length);
        if (lenCmp != 0) return lenCmp;
        return rankStrength(a.first.rank).compareTo(rankStrength(b.first.rank));
      });
      return PresidentMove(cards: legal.first);
    }

    // If opponent is about to go out, slam highest combo to take control
    if (opponentLow) {
      legal.sort((a, b) =>
          rankStrength(b.first.rank).compareTo(rankStrength(a.first.rank)));
      return PresidentMove(cards: legal.first);
    }

    // Avoid breaking a pair/triple or wasting a 2 unless hand is small
    final intact = legal.where((m) {
      final grpLen = grouped[m.first.rank]!.length;
      return grpLen == m.length && m.first.rank != 2;
    }).toList();
    if (intact.isNotEmpty) {
      intact.sort((a, b) =>
          rankStrength(a.first.rank).compareTo(rankStrength(b.first.rank)));
      return PresidentMove(cards: intact.first);
    }

    if (hands[player].length > 4 &&
        canPass &&
        legal.every((m) => m.first.rank == 2)) {
      // Save 2s when holding many cards unless we're close to winning
      return const PresidentMove(cards: <PlayingCard>[], pass: true);
    }

    legal.sort((a, b) =>
        rankStrength(a.first.rank).compareTo(rankStrength(b.first.rank)));
    return PresidentMove(cards: legal.first);
  }
}

/// President climbing card game screen (2–4P Pass & Play or vs Bots).
class PresidentScreen extends StatefulWidget {
  const PresidentScreen({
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
  State<PresidentScreen> createState() => _PresidentScreenState();
}

class _PresidentScreenState extends State<PresidentScreen> {
  late PresidentEngine _engine;
  late String _sessionId;
  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  final List<PlayingCard> _selected = <PlayingCard>[];
  int _elapsedSeconds = 0;
  bool _awaitingCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String? _lastNote;

  Timer? _clockTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.president);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty =
        cfg?.difficulty ?? widget.cache.difficultyFor(GameId.president);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    final count = (cfg?.playerCount ?? snap?.playerCount ?? (_vsBot ? 3 : 2))
        .clamp(2, 4);

    _engine = PresidentEngine(playerCount: count);
    _sessionId = 'pres_${DateTime.now().millisecondsSinceEpoch}';
    _selected.clear();
    _elapsedSeconds = 0;
    _awaitingCurtain = !_vsBot;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _lastNote = null;
    _startClock();
    _maybeTriggerBotTurn();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _restart({int? playerCount, bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset(playerCount: playerCount ?? _engine.playerCount);
      _sessionId = 'pres_${DateTime.now().millisecondsSinceEpoch}';
      _selected.clear();
      _elapsedSeconds = 0;
      _awaitingCurtain = !_vsBot;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _lastNote = null;
    });
    _maybeTriggerBotTurn();
  }

  bool _isHumanSeat(int seat) => !_vsBot || seat == 0;

  String _seatName(int seat) {
    if (_vsBot && seat > 0) {
      return _engine.playerCount <= 2
          ? 'Bot (${_difficulty.label})'
          : 'Bot $seat';
    }
    if (seat < _playerNames.length && _playerNames[seat].trim().isNotEmpty) {
      return _playerNames[seat].trim();
    }
    return 'Player ${seat + 1}';
  }

  void _maybeTriggerBotTurn() {
    _botTimer?.cancel();
    if (_engine.isFinished ||
        _awaitingCurtain ||
        _isHumanSeat(_engine.currentPlayer)) {
      return;
    }
    _botTimer = Timer(const Duration(milliseconds: 680), () {
      if (!mounted || _engine.isFinished || _isHumanSeat(_engine.currentPlayer)) {
        return;
      }
      final seat = _engine.currentPlayer;
      final move = _engine.chooseBotMove(seat, _difficulty);
      setState(() {
        if (move.pass) {
          final hadTable = _engine.tableCards.isNotEmpty;
          _engine.pass(seat);
          _lastNote = hadTable && _engine.tableCards.isEmpty
              ? '${_seatName(seat)} passed — pile cleared!'
              : '${_seatName(seat)} passed';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        } else {
          _engine.playCards(seat, move.cards);
          _lastNote =
              '${_seatName(seat)} played ${move.cards.map((c) => c.label).join(' ')}';
          ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
        }
        _finishTurnTransition(prevSeat: seat);
      });
    });
  }

  void _finishTurnTransition({required int prevSeat}) {
    _selected.clear();
    if (_engine.isFinished) {
      _handleFinish();
      return;
    }
    if (!_vsBot && _engine.currentPlayer != prevSeat) {
      _awaitingCurtain = true;
    }
    _maybeTriggerBotTurn();
  }

  Future<void> _handleFinish() async {
    _botTimer?.cancel();
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.president,
      sessionId: _sessionId,
      playerCount: _engine.playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.scores),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNewHigh);
  }

  void _toggleSelectCard(PlayingCard card) {
    final seat = _engine.currentPlayer;
    if (_engine.isFinished || _awaitingCurtain || !_isHumanSeat(seat)) return;

    setState(() {
      if (_selected.contains(card)) {
        _selected.remove(card);
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        return;
      }
      if (_selected.isNotEmpty && _selected.first.rank != card.rank) {
        // Switching to a new rank clears previous selection cleanly
        _selected.clear();
      }
      if (_selected.length < 3) {
        _selected.add(card);
        ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      }
    });
  }

  void _playSelected() {
    final seat = _engine.currentPlayer;
    if (!_engine.canPlayCards(seat, _selected)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }
    setState(() {
      final labels = _selected.map((c) => c.label).join(' ');
      _engine.playCards(seat, List<PlayingCard>.from(_selected));
      _lastNote = '${_seatName(seat)} played $labels';
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      _finishTurnTransition(prevSeat: seat);
    });
  }

  void _passTurn() {
    final seat = _engine.currentPlayer;
    if (!_engine.canPass) return;
    setState(() {
      final hadTable = _engine.tableCards.isNotEmpty;
      _engine.pass(seat);
      _lastNote = hadTable && _engine.tableCards.isEmpty
          ? '${_seatName(seat)} passed — pile cleared!'
          : '${_seatName(seat)} passed';
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      _finishTurnTransition(prevSeat: seat);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.president);
    final activeSeat = _engine.currentPlayer;
    final activeColor = ArcadeColors.playerColor(activeSeat);
    final viewSeat = _vsBot ? 0 : activeSeat;
    final hand = _engine.hands[viewSeat];
    final canPlayNow =
        _isHumanSeat(activeSeat) && _engine.canPlayCards(activeSeat, _selected);

    final String banner;
    if (_engine.isFinished) {
      banner = '${_seatName(_engine.winnerIndex!)} is President!';
    } else if (_vsBot && activeSeat != 0) {
      banner = '${_seatName(activeSeat)} is thinking...';
    } else if (_engine.tableCards.isEmpty) {
      banner = _lastNote ?? 'Open table! Lead any single, pair, or triple';
    } else {
      final need = _engine.tableCards.length;
      final label = need == 1
          ? 'single'
          : need == 2
              ? 'pair'
              : 'triple';
      banner = _lastNote ??
          'Beat ${_engine.tableCards.first.rankLabel} with higher $label (2s high!)';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restart(playerCount: c),
      activePlayer: activeSeat,
      playerCount: _engine.playerCount,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: banner,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Round complete!'
          : '${_seatName(_engine.winnerIndex!)} emptied their hand first to become President!',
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
      extraControl: _vsBot
          ? _SeatCountPill(
              current: _engine.playerCount,
              accent: meta.accentColor,
              onChanged: (c) => _restart(playerCount: c),
            )
          : null,
      board: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: activeColor.withValues(alpha: 0.45),
            width: 1.8,
          ),
        ),
        child: _awaitingCurtain
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: PassDeviceCurtain(
                    playerName: _seatName(activeSeat),
                    playerColor: activeColor,
                    prompt: _engine.tableCards.isEmpty
                        ? 'Your lead! Play any single, pair, or triple.'
                        : 'Table has ${_engine.tableCards.length}× ${_engine.tableCards.first.rankLabel}. Beat it or Pass!',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onReveal: () => setState(() => _awaitingCurtain = false),
                  ),
                ),
              )
            : Column(
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: List<Widget>.generate(_engine.playerCount, (i) {
                      final color = ArcadeColors.playerColor(i);
                      final isCurrent = i == activeSeat;
                      final passed = _engine.passedSeats.contains(i);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? color.withValues(alpha: 0.18)
                              : ArcadeColors.bgSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCurrent ? color : ArcadeColors.borderSubtle,
                          ),
                        ),
                        child: Text(
                          '${_seatName(i)}: ${_engine.hands[i].length}${passed ? ' (PASS)' : ''}',
                          style: TextStyle(
                            color: passed
                                ? ArcadeColors.textMuted
                                : isCurrent
                                    ? color
                                    : ArcadeColors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      );
                    }),
                  ),
                  Expanded(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: ArcadeColors.bgSurface.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: ArcadeColors.borderSubtle),
                        ),
                        child: _engine.tableCards.isEmpty
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: const <Widget>[
                                  Icon(
                                    Icons.layers_clear_rounded,
                                    color: ArcadeColors.violet,
                                    size: 32,
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'TABLE CLEAR — LEAD ANY COMBO',
                                    style: TextStyle(
                                      color: ArcadeColors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Wrap(
                                    spacing: 8,
                                    children: _engine.tableCards
                                        .map(
                                          (c) => PlayingCardView(
                                            card: c,
                                            width: 68,
                                            height: 96,
                                            highlighted: true,
                                          ),
                                        )
                                        .toList(),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _engine.lastPlaySeat != null
                                        ? 'By ${_seatName(_engine.lastPlaySeat!)} · ${_engine.tableCards.length}× ${_engine.tableCards.first.rankLabel}'
                                        : '',
                                    style: const TextStyle(
                                      color: ArcadeColors.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  if (_isHumanSeat(activeSeat) && !_engine.isFinished)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: <Widget>[
                          ArcadeButton(
                            label: _selected.isEmpty
                                ? 'PLAY SELECTED'
                                : 'PLAY (${_selected.length})',
                            icon: Icons.play_arrow_rounded,
                            color: ArcadeColors.emerald,
                            compact: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: canPlayNow ? _playSelected : null,
                          ),
                          ArcadeButton(
                            label: 'PASS',
                            icon: Icons.skip_next_rounded,
                            color: ArcadeColors.coral,
                            outlined: true,
                            compact: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: _engine.canPass ? _passTurn : null,
                          ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_seatName(viewSeat).toUpperCase()} HAND · 3 LOWEST, 2 HIGHEST',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 98,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List<Widget>.generate(hand.length, (i) {
                          final card = hand[i];
                          final isSel = _selected.contains(card);
                          return Padding(
                            padding: EdgeInsets.only(
                              right: i < hand.length - 1 ? 6 : 0,
                            ),
                            child: PlayingCardView(
                              card: card,
                              width: 58,
                              height: 84,
                              selected: isSel,
                              onTap: () => _toggleSelectCard(card),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ============================================================================
// 3. SPIT DUEL (SPEED MATCH)
// ============================================================================

/// 2-player Speed Match (±1 rank with A-K wrap) engine with combo streaks & AI.
class SpitDuelEngine {
  SpitDuelEngine({int? seed}) : _rng = math.Random(seed) {
    reset();
  }

  final math.Random _rng;
  late List<List<PlayingCard?>> spreads; // 2 players x 5 slots
  late List<List<PlayingCard>> stocks; // 2 players
  late List<PlayingCard> centerLeft;
  late List<PlayingCard> centerRight;
  late List<int> scores;
  late List<int> streaks;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;

  void reset() {
    final deck = DeckUtils.standardDeck(_rng, true);
    spreads = <List<PlayingCard?>>[
      List<PlayingCard?>.filled(5, null),
      List<PlayingCard?>.filled(5, null),
    ];
    stocks = <List<PlayingCard>>[
      deck.sublist(0, 26),
      deck.sublist(26, 52),
    ];
    for (int p = 0; p < 2; p++) {
      for (int s = 0; s < 5; s++) {
        spreads[p][s] = stocks[p].removeLast().copyWith(faceUp: true);
      }
    }
    centerLeft = <PlayingCard>[stocks[0].removeLast().copyWith(faceUp: true)];
    centerRight = <PlayingCard>[stocks[1].removeLast().copyWith(faceUp: true)];
    scores = <int>[0, 0];
    streaks = <int>[0, 0];
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
  }

  static bool isAdjacentRank(int a, int b) {
    final diff = (a - b).abs();
    return diff == 1 || diff == 12; // A <-> K wrap
  }

  bool canPlayOn(PlayingCard card, int pileIndex) {
    final top = pileIndex == 0 ? centerLeft.last : centerRight.last;
    return isAdjacentRank(card.rank, top.rank);
  }

  bool hasAnyMove(int player) {
    for (final card in spreads[player]) {
      if (card == null) continue;
      if (canPlayOn(card, 0) || canPlayOn(card, 1)) return true;
    }
    return false;
  }

  int remainingCards(int player) {
    final spreadCount = spreads[player].whereType<PlayingCard>().length;
    return spreadCount + stocks[player].length;
  }

  bool playSlot(int player, int slot, int pileIndex) {
    if (isFinished) return false;
    final card = spreads[player][slot];
    if (card == null || !canPlayOn(card, pileIndex)) return false;

    if (pileIndex == 0) {
      centerLeft.add(card.copyWith(faceUp: true));
    } else {
      centerRight.add(card.copyWith(faceUp: true));
    }

    streaks[player]++;
    scores[player] += 10 + (streaks[player] - 1) * 5;
    moveCount++;

    if (stocks[player].isNotEmpty) {
      spreads[player][slot] = stocks[player].removeLast().copyWith(faceUp: true);
    } else {
      spreads[player][slot] = null;
    }

    if (remainingCards(player) == 0) {
      isFinished = true;
      winnerIndex = player;
      scores[player] += 100;
    }
    return true;
  }

  /// Flips fresh center cards when stalled (from stocks or recycling center piles).
  void spitFreshCenter() {
    if (isFinished) return;
    streaks[0] = 0;
    streaks[1] = 0;

    if (stocks[0].isEmpty && centerLeft.length > 1) {
      final top = centerLeft.removeLast();
      stocks[0] = centerLeft.toList()..shuffle(_rng);
      centerLeft = <PlayingCard>[top];
    }
    if (stocks[1].isEmpty && centerRight.length > 1) {
      final top = centerRight.removeLast();
      stocks[1] = centerRight.toList()..shuffle(_rng);
      centerRight = <PlayingCard>[top];
    }

    if (stocks[0].isNotEmpty) {
      centerLeft.add(stocks[0].removeLast().copyWith(faceUp: true));
    }
    if (stocks[1].isNotEmpty) {
      centerRight.add(stocks[1].removeLast().copyWith(faceUp: true));
    }
    moveCount++;
  }

  /// Picks (slot, pileIndex) for Bot speed & chain planning.
  (int slot, int pileIndex)? chooseBotPlay(int player, BotDifficulty difficulty) {
    final candidates = <(int slot, int pileIndex)>[];
    for (int s = 0; s < 5; s++) {
      final c = spreads[player][s];
      if (c == null) continue;
      if (canPlayOn(c, 0)) candidates.add((s, 0));
      if (canPlayOn(c, 1)) candidates.add((s, 1));
    }
    if (candidates.isEmpty) return null;

    if (difficulty == BotDifficulty.easy) {
      if (_rng.nextDouble() < 0.16) return null;
      return candidates[_rng.nextInt(candidates.length)];
    }

    // Score moves by immediate follow-up chain potential in current spread
    int bestScore = -1;
    (int, int) bestMove = candidates.first;
    for (final move in candidates) {
      final playedCard = spreads[player][move.$1]!;
      final nextLeft = move.$2 == 0 ? playedCard.rank : centerLeft.last.rank;
      final nextRight = move.$2 == 1 ? playedCard.rank : centerRight.last.rank;

      int followUps = 0;
      int twoPly = 0;
      for (int s2 = 0; s2 < 5; s2++) {
        if (s2 == move.$1) continue;
        final c2 = spreads[player][s2];
        if (c2 == null) continue;
        if (isAdjacentRank(c2.rank, nextLeft) ||
            isAdjacentRank(c2.rank, nextRight)) {
          followUps++;
          if (difficulty == BotDifficulty.superHard) {
            for (int s3 = 0; s3 < 5; s3++) {
              if (s3 == move.$1 || s3 == s2) continue;
              final c3 = spreads[player][s3];
              if (c3 == null) continue;
              if (isAdjacentRank(c3.rank, c2.rank)) {
                twoPly++;
              }
            }
          }
        }
      }
      final total = followUps * 10 + twoPly * 4;
      if (total > bestScore) {
        bestScore = total;
        bestMove = move;
      }
    }
    return bestMove;
  }
}

/// Speed Match (Spit Duel) screen with live vs Bot AI and Pass & Play timed bursts.
class SpitDuelScreen extends StatefulWidget {
  const SpitDuelScreen({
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
  State<SpitDuelScreen> createState() => _SpitDuelScreenState();
}

class _SpitDuelScreenState extends State<SpitDuelScreen> {
  static const int _burstDuration = 15;
  static const int _maxPassPlayBursts = 8; // 4 bursts per player max

  late SpitDuelEngine _engine;
  late String _sessionId;
  bool _vsBot = false;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _activePlayer = 0;
  int _burstSecondsLeft = _burstDuration;
  int _completedBursts = 0;
  int? _selectedSlot;
  int _elapsedSeconds = 0;
  bool _awaitingCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.spitDuel);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty =
        cfg?.difficulty ?? widget.cache.difficultyFor(GameId.spitDuel);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;

    _engine = SpitDuelEngine();
    _sessionId = 'spit_${DateTime.now().millisecondsSinceEpoch}';
    _activePlayer = 0;
    _burstSecondsLeft = _burstDuration;
    _completedBursts = 0;
    _selectedSlot = null;
    _elapsedSeconds = 0;
    _awaitingCurtain = !_vsBot;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _startClock();
    _startBotLoopIfNeeded();
  }

  void _restart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = 'spit_${DateTime.now().millisecondsSinceEpoch}';
      _activePlayer = 0;
      _burstSecondsLeft = _burstDuration;
      _completedBursts = 0;
      _selectedSlot = null;
      _elapsedSeconds = 0;
      _awaitingCurtain = !_vsBot;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _startBotLoopIfNeeded();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished || _awaitingCurtain) return;
      setState(() {
        _elapsedSeconds++;
        if (!_vsBot) {
          _burstSecondsLeft--;
          if (_burstSecondsLeft <= 0) {
            _endCurrentBurst();
          } else if (_burstSecondsLeft <= 3) {
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
          }
        }
      });
    });
  }

  void _startBotLoopIfNeeded() {
    _botTimer?.cancel();
    if (!_vsBot || _engine.isFinished) return;
    final int intervalMs;
    switch (_difficulty) {
      case BotDifficulty.easy:
        intervalMs = 1500;
      case BotDifficulty.hard:
        intervalMs = 920;
      case BotDifficulty.superHard:
        intervalMs = 480;
    }
    _botTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (!mounted || _engine.isFinished || !_vsBot) return;
      final botMove = _engine.chooseBotPlay(1, _difficulty);
      setState(() {
        if (botMove != null) {
          _engine.playSlot(1, botMove.$1, botMove.$2);
          ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
          if (_engine.isFinished) {
            _finishMatch();
          }
        } else if (!_engine.hasAnyMove(0) && !_engine.hasAnyMove(1)) {
          _engine.spitFreshCenter();
          ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
        }
      });
    });
  }

  void _endCurrentBurst() {
    _selectedSlot = null;
    _completedBursts++;
    _engine.streaks[_activePlayer] = 0;
    if (_completedBursts >= _maxPassPlayBursts) {
      // Decide winner by remaining cards, then higher combo score
      final rem0 = _engine.remainingCards(0);
      final rem1 = _engine.remainingCards(1);
      if (rem0 != rem1) {
        _engine.winnerIndex = rem0 < rem1 ? 0 : 1;
      } else {
        final s0 = _engine.scores[0];
        final s1 = _engine.scores[1];
        _engine.winnerIndex = s0 == s1 ? null : (s0 > s1 ? 0 : 1);
      }
      _engine.isFinished = true;
      _finishMatch();
      return;
    }

    _activePlayer = 1 - _activePlayer;
    _burstSecondsLeft = _burstDuration;
    _awaitingCurtain = true;
    if (!_engine.hasAnyMove(_activePlayer)) {
      _engine.spitFreshCenter();
    }
  }

  Future<void> _finishMatch() async {
    _botTimer?.cancel();
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.spitDuel,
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
    setState(() => _isNewHighScore = isNewHigh);
  }

  String _seatName(int idx) {
    if (_vsBot && idx == 1) return 'Bot (${_difficulty.label})';
    if (idx < _playerNames.length && _playerNames[idx].trim().isNotEmpty) {
      return _playerNames[idx].trim();
    }
    return 'Player ${idx + 1}';
  }

  void _handleSpreadTap(int slot) {
    if (_engine.isFinished || _awaitingCurtain) return;
    final player = _vsBot ? 0 : _activePlayer;
    final card = _engine.spreads[player][slot];
    if (card == null) return;

    final canLeft = _engine.canPlayOn(card, 0);
    final canRight = _engine.canPlayOn(card, 1);
    if (!canLeft && !canRight) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }

    setState(() {
      if (canLeft && canRight) {
        if (_selectedSlot == slot) {
          // Double-tap / confirm plays onto left pile by default
          _playOntoPile(player, slot, 0);
        } else {
          _selectedSlot = slot;
          ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
        }
      } else {
        _playOntoPile(player, slot, canLeft ? 0 : 1);
      }
    });
  }

  void _handleCenterPileTap(int pileIndex) {
    if (_engine.isFinished || _awaitingCurtain || _selectedSlot == null) return;
    final player = _vsBot ? 0 : _activePlayer;
    final slot = _selectedSlot!;
    final card = _engine.spreads[player][slot];
    if (card == null || !_engine.canPlayOn(card, pileIndex)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }
    setState(() {
      _playOntoPile(player, slot, pileIndex);
    });
  }

  void _playOntoPile(int player, int slot, int pileIndex) {
    _selectedSlot = null;
    if (_engine.playSlot(player, slot, pileIndex)) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        _engine.streaks[player] >= 3 ? ArcadeSfx.score : ArcadeSfx.move,
      );
      if (_engine.isFinished) {
        _finishMatch();
      }
    }
  }

  void _handleSpitFlip() {
    if (_engine.isFinished || _awaitingCurtain) return;
    setState(() {
      _selectedSlot = null;
      _engine.spitFreshCenter();
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.spitDuel);
    final viewer = _vsBot ? 0 : _activePlayer;
    final opponent = 1 - viewer;
    final activeColor = ArcadeColors.playerColor(viewer);
    final streak = _engine.streaks[viewer];

    final String banner;
    if (_engine.isFinished) {
      banner = _engine.winnerIndex == null
          ? 'Tie speed duel!'
          : '${_seatName(_engine.winnerIndex!)} wins the duel!';
    } else if (_vsBot) {
      banner = streak >= 2
          ? '${streak}× COMBO STREAK! Play ±1 rank (A↔K wraps)'
          : 'Tap glowing cards to chain ±1 onto center piles';
    } else {
      banner =
          '${_seatName(viewer)} burst: ${_burstSecondsLeft}s left · ${streak}× streak';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      activePlayer: viewer,
      playerCount: 2,
      scores: _engine.scores,
      scoreUnit: ' pts',
      statusBanner: banner,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Deadlock tie at ${_engine.scores[0]} pts!'
          : '${_seatName(_engine.winnerIndex!)} cleared faster with ${_engine.scores[_engine.winnerIndex!]} combo pts!',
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
      board: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ArcadeColors.bgBoard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: activeColor.withValues(alpha: 0.45),
            width: 1.8,
          ),
        ),
        child: _awaitingCurtain
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: PassDeviceCurtain(
                    playerName: _seatName(_activePlayer),
                    playerColor: ArcadeColors.playerColor(_activePlayer),
                    prompt:
                        '15-second speed burst! ${_engine.remainingCards(_activePlayer)} cards left to shed.',
                    buttonLabel: 'START 15s BURST',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onReveal: () => setState(() => _awaitingCurtain = false),
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final cardW = ((constraints.maxWidth - 36) / 5)
                      .clamp(44.0, 74.0);
                  final cardH = (cardW * 1.42).clamp(62.0, 104.0);

                  return Column(
                    children: <Widget>[
                      // Opponent spread status
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            '${_seatName(opponent)}: ${_engine.remainingCards(opponent)} cards left',
                            style: TextStyle(
                              color: ArcadeColors.playerColor(opponent),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (!_vsBot)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (_burstSecondsLeft <= 5
                                        ? ArcadeColors.coral
                                        : ArcadeColors.amber)
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${_burstSecondsLeft}s',
                                style: TextStyle(
                                  color: _burstSecondsLeft <= 5
                                      ? ArcadeColors.coral
                                      : ArcadeColors.amber,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List<Widget>.generate(5, (s) {
                          final card = _engine.spreads[opponent][s];
                          return Padding(
                            padding: EdgeInsets.only(left: s == 0 ? 0 : 6),
                            child: card == null
                                ? _SpitEmptySlot(width: cardW * 0.72, height: cardH * 0.72)
                                : PlayingCardView(
                                    card: card.copyWith(faceUp: _vsBot),
                                    width: cardW * 0.72,
                                    height: cardH * 0.72,
                                    compact: true,
                                  ),
                          );
                        }),
                      ),
                      // Center dual piles
                      Expanded(
                        child: Center(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              _buildCenterPile(0, cardW * 1.15, cardH * 1.15),
                              const SizedBox(width: 18),
                              _buildCenterPile(1, cardW * 1.15, cardH * 1.15),
                            ],
                          ),
                        ),
                      ),
                      // Spit / End Burst controls
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: <Widget>[
                            ArcadeButton(
                              label: 'FLIP NEW CENTER',
                              icon: Icons.autorenew_rounded,
                              color: ArcadeColors.amber,
                              outlined: true,
                              compact: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: _handleSpitFlip,
                            ),
                            if (!_vsBot)
                              ArcadeButton(
                                label: 'END BURST',
                                icon: Icons.timer_off_rounded,
                                color: ArcadeColors.cyan,
                                outlined: true,
                                compact: true,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () =>
                                    setState(() => _endCurrentBurst()),
                              ),
                          ],
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${_seatName(viewer).toUpperCase()} SPREAD · STOCK: ${_engine.stocks[viewer].length}',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List<Widget>.generate(5, (s) {
                          final card = _engine.spreads[viewer][s];
                          if (card == null) {
                            return Padding(
                              padding: EdgeInsets.only(left: s == 0 ? 0 : 6),
                              child: _SpitEmptySlot(width: cardW, height: cardH),
                            );
                          }
                          final playable = _engine.canPlayOn(card, 0) ||
                              _engine.canPlayOn(card, 1);
                          return Padding(
                            padding: EdgeInsets.only(left: s == 0 ? 0 : 6),
                            child: PlayingCardView(
                              card: card,
                              width: cardW,
                              height: cardH,
                              selected: _selectedSlot == s,
                              highlighted: playable && _selectedSlot != s,
                              dimmed: !playable,
                              onTap: () => _handleSpreadTap(s),
                            ),
                          );
                        }),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildCenterPile(int pileIndex, double width, double height) {
    final top = pileIndex == 0
        ? _engine.centerLeft.last
        : _engine.centerRight.last;
    final viewer = _vsBot ? 0 : _activePlayer;
    bool acceptsSelected = false;
    if (_selectedSlot != null) {
      final selCard = _engine.spreads[viewer][_selectedSlot!];
      if (selCard != null) {
        acceptsSelected = _engine.canPlayOn(selCard, pileIndex);
      }
    }

    return PlayingCardView(
      card: top,
      width: width.clamp(56.0, 86.0),
      height: height.clamp(80.0, 122.0),
      highlighted: acceptsSelected,
      accentColor: ArcadeColors.emerald,
      onTap: () => _handleCenterPileTap(pileIndex),
    );
  }
}

class _SpitEmptySlot extends StatelessWidget {
  const _SpitEmptySlot({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: ArcadeColors.bgElevated.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
    );
  }
}

class _SeatCountPill extends StatelessWidget {
  const _SeatCountPill({
    required this.current,
    required this.accent,
    required this.onChanged,
  });

  final int current;
  final Color accent;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ArcadeColors.bgElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <int>[2, 3, 4].map((count) {
          final selected = count == current;
          return GestureDetector(
            onTap: () {
              if (!selected) onChanged(count);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? accent.withValues(alpha: 0.24)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${count}P',
                style: TextStyle(
                  color: selected ? accent : ArcadeColors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
