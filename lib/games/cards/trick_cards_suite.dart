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

class TrickPlay {
  const TrickPlay({required this.seat, required this.card});
  final int seat;
  final PlayingCard card;
}

// ============================================================================
// 1. HEARTS (4-SEAT TRICK-TAKING)
// ============================================================================

/// Complete 4-seat Hearts engine with Shoot the Moon and 3-tier ducking/voiding AI.
class HeartsEngine {
  HeartsEngine({int? seed}) : _rng = math.Random(seed) {
    reset();
  }

  final math.Random _rng;
  late List<List<PlayingCard>> hands;
  late List<int> penalties;
  late List<int> tricksWon;
  final Set<PlayingCard> playedCards = <PlayingCard>{};
  List<TrickPlay> currentTrick = <TrickPlay>[];
  List<TrickPlay> lastResolvedTrick = <TrickPlay>[];
  int? lastTrickWinner;
  int trickNumber = 1;
  int currentSeat = 0;
  bool heartsBroken = false;
  bool awaitingTrickClear = false;
  bool isFinished = false;
  int? winnerIndex;
  bool moonShot = false;
  int? moonShooterSeat;
  int moveCount = 0;

  static const PlayingCard twoOfClubs =
      PlayingCard(suit: CardSuit.clubs, rank: 2);
  static const PlayingCard queenOfSpades =
      PlayingCard(suit: CardSuit.spades, rank: 12);

  void reset() {
    final deck = DeckUtils.standardDeck(_rng, true);
    hands = List<List<PlayingCard>>.generate(4, (_) => <PlayingCard>[]);
    for (int i = 0; i < 52; i++) {
      hands[i % 4].add(deck[i]);
    }
    int starter = 0;
    for (int s = 0; s < 4; s++) {
      hands[s] = DeckUtils.sortBySuitAndRank(hands[s], aceHigh: true);
      if (hands[s].contains(twoOfClubs)) {
        starter = s;
      }
    }
    penalties = List<int>.filled(4, 0);
    tricksWon = List<int>.filled(4, 0);
    playedCards.clear();
    currentTrick = <TrickPlay>[];
    lastResolvedTrick = <TrickPlay>[];
    lastTrickWinner = null;
    trickNumber = 1;
    currentSeat = starter;
    heartsBroken = false;
    awaitingTrickClear = false;
    isFinished = false;
    winnerIndex = null;
    moonShot = false;
    moonShooterSeat = null;
    moveCount = 0;
  }

  static int cardPenalty(PlayingCard c) {
    if (c.suit == CardSuit.hearts) return 1;
    if (c == queenOfSpades) return 13;
    return 0;
  }

  List<PlayingCard> legalCardsFor(int seat) {
    final hand = hands[seat];
    if (hand.isEmpty) return const <PlayingCard>[];

    // Very first card of the hand must be 2 of Clubs
    if (trickNumber == 1 && currentTrick.isEmpty && hand.contains(twoOfClubs)) {
      return <PlayingCard>[twoOfClubs];
    }

    if (currentTrick.isEmpty) {
      if (heartsBroken) return List<PlayingCard>.from(hand);
      final nonHearts =
          hand.where((c) => c.suit != CardSuit.hearts).toList();
      return nonHearts.isNotEmpty ? nonHearts : List<PlayingCard>.from(hand);
    }

    final leadSuit = currentTrick.first.card.suit;
    final following = hand.where((c) => c.suit == leadSuit).toList();
    if (following.isNotEmpty) return following;

    // On trick 1, cannot slough Hearts or Q♠ unless hand has only point cards
    if (trickNumber == 1) {
      final safe = hand.where((c) => cardPenalty(c) == 0).toList();
      if (safe.isNotEmpty) return safe;
    }
    return List<PlayingCard>.from(hand);
  }

  bool playCard(int seat, PlayingCard card) {
    if (isFinished || awaitingTrickClear || seat != currentSeat) return false;
    final legal = legalCardsFor(seat);
    if (!legal.contains(card)) return false;

    hands[seat].remove(card);
    playedCards.add(card);
    if (card.suit == CardSuit.hearts) {
      heartsBroken = true;
    }
    currentTrick.add(TrickPlay(seat: seat, card: card));
    moveCount++;

    if (currentTrick.length < 4) {
      currentSeat = (currentSeat + 1) % 4;
      return true;
    }

    // Resolve completed 4-card trick
    final leadSuit = currentTrick.first.card.suit;
    TrickPlay best = currentTrick.first;
    int trickPts = 0;
    for (final play in currentTrick) {
      trickPts += cardPenalty(play.card);
      if (play.card.suit == leadSuit &&
          play.card.aceHighRank > best.card.aceHighRank) {
        best = play;
      }
    }

    lastResolvedTrick = List<TrickPlay>.from(currentTrick);
    lastTrickWinner = best.seat;
    tricksWon[best.seat]++;
    penalties[best.seat] += trickPts;
    awaitingTrickClear = true;
    return true;
  }

  void advanceAfterTrickResolution() {
    if (!awaitingTrickClear) return;
    awaitingTrickClear = false;
    currentTrick.clear();

    if (trickNumber >= 13) {
      _finalizeHand();
      return;
    }

    trickNumber++;
    currentSeat = lastTrickWinner!;
  }

  void _finalizeHand() {
    isFinished = true;
    // Check Shoot the Moon
    for (int s = 0; s < 4; s++) {
      if (penalties[s] == 26) {
        moonShot = true;
        moonShooterSeat = s;
        for (int other = 0; other < 4; other++) {
          penalties[other] = other == s ? 0 : 26;
        }
        break;
      }
    }

    int lowest = penalties[0];
    int bestSeat = 0;
    bool tie = false;
    for (int s = 1; s < 4; s++) {
      if (penalties[s] < lowest) {
        lowest = penalties[s];
        bestSeat = s;
        tie = false;
      } else if (penalties[s] == lowest) {
        tie = true;
      }
    }
    winnerIndex = tie ? null : bestSeat;
  }

  PlayingCard chooseBotCard(int seat, BotDifficulty difficulty) {
    final legal = legalCardsFor(seat);
    if (legal.length == 1) return legal.first;

    if (difficulty == BotDifficulty.easy) {
      return legal[_rng.nextInt(legal.length)];
    }

    final queenSeen = playedCards.contains(queenOfSpades);

    if (currentTrick.isEmpty) {
      // Leading
      final suitGroups = <CardSuit, List<PlayingCard>>{};
      for (final c in legal) {
        suitGroups.putIfAbsent(c.suit, () => <PlayingCard>[]).add(c);
      }

      if (difficulty == BotDifficulty.superHard) {
        // Avoid leading A♠ or K♠ if Q♠ is still out; prefer short weak suit to create voids
        final safeLeads = legal.where((c) {
          if (!queenSeen &&
              c.suit == CardSuit.spades &&
              c.aceHighRank >= 13) {
            return false;
          }
          return true;
        }).toList();
        final pool = safeLeads.isNotEmpty ? safeLeads : legal;
        pool.sort((a, b) {
          final lenA = suitGroups[a.suit]!.length;
          final lenB = suitGroups[b.suit]!.length;
          // Prefer low rank, then shorter suit for voiding
          final rankCmp = a.aceHighRank.compareTo(b.aceHighRank);
          if (rankCmp != 0) return rankCmp;
          return lenA.compareTo(lenB);
        });
        return pool.first;
      }

      // Hard: lead lowest non-heart card
      final sorted = List<PlayingCard>.from(legal)
        ..sort((a, b) => a.aceHighRank.compareTo(b.aceHighRank));
      return sorted.first;
    }

    final leadSuit = currentTrick.first.card.suit;
    final hasLeadSuit = legal.first.suit == leadSuit;
    int highestLeadRank = 0;
    int trickPts = 0;
    for (final play in currentTrick) {
      trickPts += cardPenalty(play.card);
      if (play.card.suit == leadSuit &&
          play.card.aceHighRank > highestLeadRank) {
        highestLeadRank = play.card.aceHighRank;
      }
    }

    // Check if an opponent is threatening to Shoot the Moon
    int? moonThreatSeat;
    if (difficulty == BotDifficulty.superHard) {
      int nonZeroSeats = 0;
      int candidate = -1;
      for (int s = 0; s < 4; s++) {
        if (penalties[s] > 0) {
          nonZeroSeats++;
          candidate = s;
        }
      }
      if (nonZeroSeats == 1 && penalties[candidate] >= 14 && candidate != seat) {
        moonThreatSeat = candidate;
      }
    }

    if (hasLeadSuit) {
      final under = legal
          .where((c) => c.aceHighRank < highestLeadRank)
          .toList()
        ..sort((a, b) => b.aceHighRank.compareTo(a.aceHighRank));
      final over = legal
          .where((c) => c.aceHighRank > highestLeadRank)
          .toList()
        ..sort((a, b) => a.aceHighRank.compareTo(b.aceHighRank));

      if (moonThreatSeat != null && trickPts > 0 && over.isNotEmpty) {
        // Deliberately take a cheap Heart to stop a Shoot the Moon
        if (over.first != queenOfSpades) return over.first;
      }

      // Duck with the highest card still below current winner!
      if (under.isNotEmpty) {
        // Avoid winning with Q♠ if ducking
        return under.first;
      }

      // Forced to overtake: if last to play and trick has 0 points (and not Spades with Q♠), dump highest safe
      if (currentTrick.length == 3 && trickPts == 0) {
        final safeOver = over.where((c) => c != queenOfSpades).toList();
        if (safeOver.isNotEmpty) return safeOver.last;
      }
      // Otherwise play lowest over card (never Q♠ unless forced)
      final nonQueen = over.where((c) => c != queenOfSpades).toList();
      return nonQueen.isNotEmpty ? nonQueen.first : over.first;
    }

    // Void in lead suit: slough dangerous penalty cards first!
    if (legal.contains(queenOfSpades)) return queenOfSpades;

    final rankedSlough = List<PlayingCard>.from(legal)
      ..sort((a, b) {
        int danger(PlayingCard c) {
          if (c.suit == CardSuit.hearts) return 200 + c.aceHighRank;
          if (!queenSeen && c.suit == CardSuit.spades && c.aceHighRank >= 13) {
            return 170 + c.aceHighRank;
          }
          return c.aceHighRank;
        }

        return danger(b).compareTo(danger(a));
      });
    return rankedSlough.first;
  }
}

/// 4-seat Hearts screen supporting Pass & Play + AI seats.
class HeartsScreen extends StatefulWidget {
  const HeartsScreen({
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
  State<HeartsScreen> createState() => _HeartsScreenState();
}

class _HeartsScreenState extends State<HeartsScreen> {
  late HeartsEngine _engine;
  late String _sessionId;
  bool _vsBot = false;
  int _humanSeats = 1; // 1 in vsBot, 2..4 in Pass & Play
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _elapsedSeconds = 0;
  bool _awaitingCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _stepTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.hearts);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _stepTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.hearts);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _humanSeats = _vsBot
        ? 1
        : (cfg?.playerCount ?? snap?.playerCount ?? 2).clamp(2, 4);

    _engine = HeartsEngine();
    _sessionId = 'hearts_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _awaitingCurtain = _humanSeats > 1 && _isHumanSeat(_engine.currentSeat);
    _startClock();
    _scheduleNextStep();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _restart({int? humanCount, bool? nextVsBot}) {
    _stepTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      if (_vsBot) {
        _humanSeats = 1;
      } else if (humanCount != null) {
        _humanSeats = humanCount.clamp(2, 4);
      } else if (_humanSeats < 2) {
        _humanSeats = 2;
      }
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = 'hearts_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _awaitingCurtain = _humanSeats > 1 && _isHumanSeat(_engine.currentSeat);
    });
    _scheduleNextStep();
  }

  bool _isHumanSeat(int seat) => seat < _humanSeats;

  String _seatName(int seat) {
    if (_isHumanSeat(seat)) {
      if (seat < _playerNames.length && _playerNames[seat].trim().isNotEmpty) {
        return _playerNames[seat].trim();
      }
      return 'Player ${seat + 1}';
    }
    return 'Bot $seat (${_difficulty.label})';
  }

  void _scheduleNextStep() {
    _stepTimer?.cancel();
    if (_engine.isFinished || _awaitingCurtain) return;

    if (_engine.awaitingTrickClear) {
      _stepTimer = Timer(const Duration(milliseconds: 950), () {
        if (!mounted) return;
        setState(() {
          final prevHumanLead =
              _humanSeats > 1 && _isHumanSeat(_engine.lastTrickWinner ?? 0);
          _engine.advanceAfterTrickResolution();
          if (_engine.isFinished) {
            _handleFinish();
            return;
          }
          if (prevHumanLead && _isHumanSeat(_engine.currentSeat)) {
            _awaitingCurtain = true;
          }
        });
        _scheduleNextStep();
      });
      return;
    }

    if (!_isHumanSeat(_engine.currentSeat)) {
      _stepTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted ||
            _engine.isFinished ||
            _engine.awaitingTrickClear ||
            _isHumanSeat(_engine.currentSeat)) {
          return;
        }
        final seat = _engine.currentSeat;
        final card = _engine.chooseBotCard(seat, _difficulty);
        setState(() {
          _engine.playCard(seat, card);
          ArcadeAudioService.instance.playSfx(
            HeartsEngine.cardPenalty(card) > 0 ? ArcadeSfx.capture : ArcadeSfx.move,
          );
          if (!_engine.awaitingTrickClear &&
              _humanSeats > 1 &&
              _isHumanSeat(_engine.currentSeat)) {
            _awaitingCurtain = true;
          }
        });
        _scheduleNextStep();
      });
    }
  }

  Future<void> _handleFinish() async {
    _stepTimer?.cancel();
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    // Store inverted score (26 - penalty) or raw penalty? Wait: recordResult tracks highScore
    // as p0Score > prevHigh; storing (26 - penalty) gives higher score for better play!
    // Wait: GameShell HUD shows penalties directly, let's keep VictoryOverlay consistent:
    // Actually passing 26 - penalty would differ from HUD penalties! Let's pass penalties
    // directly so VictoryOverlay matches HUD (`P1: 2`, `Bot 1: 14`) cleanly.
    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.hearts,
      sessionId: _sessionId,
      playerCount: 4,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _engine.moveCount,
      scores: List<int>.from(_engine.penalties),
      winnerIndex: _engine.winnerIndex,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() => _isNewHighScore = isNewHigh);
  }

  void _onHumanCardTap(PlayingCard card) {
    final seat = _engine.currentSeat;
    if (_engine.isFinished ||
        _engine.awaitingTrickClear ||
        _awaitingCurtain ||
        !_isHumanSeat(seat)) {
      return;
    }
    final legal = _engine.legalCardsFor(seat);
    if (!legal.contains(card)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }

    setState(() {
      _engine.playCard(seat, card);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        HeartsEngine.cardPenalty(card) > 0 ? ArcadeSfx.capture : ArcadeSfx.move,
      );
      if (!_engine.awaitingTrickClear &&
          _humanSeats > 1 &&
          _isHumanSeat(_engine.currentSeat)) {
        _awaitingCurtain = true;
      }
    });
    _scheduleNextStep();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.hearts);
    final activeSeat = _engine.currentSeat;
    final activeColor = ArcadeColors.playerColor(activeSeat);
    final viewSeat = _isHumanSeat(activeSeat) ? activeSeat : 0;
    final hand = _engine.hands[viewSeat];
    final legal = _isHumanSeat(activeSeat) && !_engine.awaitingTrickClear
        ? _engine.legalCardsFor(activeSeat)
        : const <PlayingCard>[];

    final String banner;
    if (_engine.isFinished) {
      banner = _engine.moonShot
          ? '${_seatName(_engine.moonShooterSeat!)} SHOT THE MOON!'
          : 'Hand complete — lowest penalty wins!';
    } else if (_engine.awaitingTrickClear && _engine.lastTrickWinner != null) {
      banner =
          '${_seatName(_engine.lastTrickWinner!)} took Trick ${_engine.trickNumber}/13';
    } else if (!_isHumanSeat(activeSeat)) {
      banner = 'Trick ${_engine.trickNumber}/13 · ${_seatName(activeSeat)} playing...';
    } else {
      banner =
          'Trick ${_engine.trickNumber}/13 · ${_engine.heartsBroken ? 'Hearts Broken ♥' : 'Hearts Safe'}';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: List<String>.generate(4, _seatName),
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restart(humanCount: c),
      activePlayer: activeSeat,
      playerCount: 4,
      scores: _engine.penalties,
      scoreUnit: ' pts',
      statusBanner: banner,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.moonShot
          ? '${_seatName(_engine.moonShooterSeat!)} Shot the Moon (0 pts, others +26)!'
          : _engine.winnerIndex == null
              ? 'Tied for lowest penalty points!'
              : '${_seatName(_engine.winnerIndex!)} dodged the penalty cards with ${_engine.penalties[_engine.winnerIndex!]} pts!',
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
                    playerName: _seatName(activeSeat),
                    playerColor: activeColor,
                    prompt: _engine.currentTrick.isEmpty
                        ? 'Trick ${_engine.trickNumber}/13 · Your lead!'
                        : 'Trick ${_engine.trickNumber}/13 · Follow ${_engine.currentTrick.first.card.suit.symbol} if able.',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onReveal: () {
                      setState(() => _awaitingCurtain = false);
                      _scheduleNextStep();
                    },
                  ),
                ),
              )
            : Column(
                children: <Widget>[
                  _TrickTableWidget(
                    plays: _engine.currentTrick,
                    seatNames: List<String>.generate(4, _seatName),
                    winnerSeat:
                        _engine.awaitingTrickClear ? _engine.lastTrickWinner : null,
                    centerLabel:
                        'TRICK ${_engine.trickNumber}/13\n${_engine.heartsBroken ? '♥ BROKEN' : 'NO ♥ LEAD'}',
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_seatName(viewSeat).toUpperCase()} HAND (${hand.length})',
                      style: TextStyle(
                        color: ArcadeColors.playerColor(viewSeat),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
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
                          final canPlay = _isHumanSeat(activeSeat) &&
                              viewSeat == activeSeat &&
                              !_engine.awaitingTrickClear &&
                              legal.contains(card);
                          return Padding(
                            padding: EdgeInsets.only(
                              right: i < hand.length - 1 ? 6 : 0,
                            ),
                            child: PlayingCardView(
                              card: card,
                              width: 56,
                              height: 82,
                              highlighted: canPlay,
                              dimmed: _isHumanSeat(activeSeat) &&
                                  !_engine.awaitingTrickClear &&
                                  !canPlay,
                              onTap: () => _onHumanCardTap(card),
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
// 2. SPADES (4-SEAT BID & TRUMP)
// ============================================================================

enum SpadesPhase { bidding, playing, finished }

/// Complete 4-seat Spades engine with 0..13 bidding, trump rules, and 3-tier AI.
class SpadesEngine {
  SpadesEngine({int? seed}) : _rng = math.Random(seed) {
    reset();
  }

  final math.Random _rng;
  late List<List<PlayingCard>> hands;
  late List<int?> bids;
  late List<int> tricksWon;
  late List<int> scores;
  final Set<PlayingCard> playedCards = <PlayingCard>{};
  List<TrickPlay> currentTrick = <TrickPlay>[];
  int? lastTrickWinner;
  int trickNumber = 1;
  int currentSeat = 0;
  SpadesPhase phase = SpadesPhase.bidding;
  bool spadesBroken = false;
  bool awaitingTrickClear = false;
  int? winnerIndex;
  int moveCount = 0;

  bool get isFinished => phase == SpadesPhase.finished;

  void reset() {
    final deck = DeckUtils.standardDeck(_rng, true);
    hands = List<List<PlayingCard>>.generate(4, (_) => <PlayingCard>[]);
    for (int i = 0; i < 52; i++) {
      hands[i % 4].add(deck[i]);
    }
    for (int s = 0; s < 4; s++) {
      hands[s] = DeckUtils.sortBySuitAndRank(hands[s], aceHigh: true);
    }
    bids = List<int?>.filled(4, null);
    tricksWon = List<int>.filled(4, 0);
    scores = List<int>.filled(4, 0);
    playedCards.clear();
    currentTrick = <TrickPlay>[];
    lastTrickWinner = null;
    trickNumber = 1;
    currentSeat = 0;
    phase = SpadesPhase.bidding;
    spadesBroken = false;
    awaitingTrickClear = false;
    winnerIndex = null;
    moveCount = 0;
  }

  bool placeBid(int seat, int bid) {
    if (phase != SpadesPhase.bidding || seat != currentSeat) return false;
    if (bid < 0 || bid > 13) return false;
    bids[seat] = bid;
    moveCount++;

    if (bids.every((b) => b != null)) {
      phase = SpadesPhase.playing;
      currentSeat = 0;
    } else {
      currentSeat = (currentSeat + 1) % 4;
    }
    return true;
  }

  int chooseBotBid(int seat, BotDifficulty difficulty) {
    final hand = hands[seat];
    final spades = hand.where((c) => c.suit == CardSuit.spades).toList();
    double est = 0;

    for (final c in hand) {
      if (c.suit == CardSuit.spades) {
        if (c.rank == 1) {
          est += 1.0;
        } else if (c.rank == 13) {
          est += 0.9;
        } else if (c.rank == 12) {
          est += 0.7;
        } else if (c.rank >= 10) {
          est += 0.4;
        }
      } else {
        if (c.rank == 1) {
          est += 0.95;
        } else if (c.rank == 13) {
          est += 0.65;
        } else if (c.rank == 12 &&
            hand.where((x) => x.suit == c.suit).length >= 3) {
          est += 0.3;
        }
      }
    }

    if (spades.length > 3) {
      est += (spades.length - 3) * 0.55;
    }

    if (difficulty == BotDifficulty.superHard) {
      for (final suit in CardSuit.values) {
        if (suit == CardSuit.spades) continue;
        final cnt = hand.where((c) => c.suit == suit).length;
        if (cnt == 0 && spades.isNotEmpty) est += 0.8;
        if (cnt == 1 && spades.length >= 2) est += 0.45;
      }
      // Nil check if truly weak hand
      if (est < 0.75 && spades.every((c) => c.aceHighRank <= 9)) {
        return 0;
      }
      return est.round().clamp(1, 13);
    }

    if (difficulty == BotDifficulty.easy) {
      final noisy = est.round() + (_rng.nextInt(3) - 1);
      return noisy.clamp(1, 7);
    }

    return est.round().clamp(1, 10);
  }

  List<PlayingCard> legalCardsFor(int seat) {
    final hand = hands[seat];
    if (hand.isEmpty || phase != SpadesPhase.playing) {
      return const <PlayingCard>[];
    }
    if (currentTrick.isEmpty) {
      if (spadesBroken) return List<PlayingCard>.from(hand);
      final nonSpades =
          hand.where((c) => c.suit != CardSuit.spades).toList();
      return nonSpades.isNotEmpty ? nonSpades : List<PlayingCard>.from(hand);
    }

    final leadSuit = currentTrick.first.card.suit;
    final following = hand.where((c) => c.suit == leadSuit).toList();
    return following.isNotEmpty ? following : List<PlayingCard>.from(hand);
  }

  static int _trickStrength(PlayingCard card, CardSuit leadSuit) {
    if (card.suit == CardSuit.spades) return 100 + card.aceHighRank;
    if (card.suit == leadSuit) return card.aceHighRank;
    return 0;
  }

  bool playCard(int seat, PlayingCard card) {
    if (phase != SpadesPhase.playing || awaitingTrickClear || seat != currentSeat) {
      return false;
    }
    final legal = legalCardsFor(seat);
    if (!legal.contains(card)) return false;

    hands[seat].remove(card);
    playedCards.add(card);
    if (card.suit == CardSuit.spades) {
      spadesBroken = true;
    }
    currentTrick.add(TrickPlay(seat: seat, card: card));
    moveCount++;

    if (currentTrick.length < 4) {
      currentSeat = (currentSeat + 1) % 4;
      return true;
    }

    final leadSuit = currentTrick.first.card.suit;
    TrickPlay best = currentTrick.first;
    for (final play in currentTrick.skip(1)) {
      if (_trickStrength(play.card, leadSuit) >
          _trickStrength(best.card, leadSuit)) {
        best = play;
      }
    }
    lastTrickWinner = best.seat;
    tricksWon[best.seat]++;
    awaitingTrickClear = true;
    return true;
  }

  void advanceAfterTrickResolution() {
    if (!awaitingTrickClear) return;
    awaitingTrickClear = false;
    currentTrick.clear();

    if (trickNumber >= 13) {
      _finalizeRound();
      return;
    }
    trickNumber++;
    currentSeat = lastTrickWinner!;
  }

  void _finalizeRound() {
    phase = SpadesPhase.finished;
    for (int s = 0; s < 4; s++) {
      final bid = bids[s] ?? 0;
      final won = tricksWon[s];
      if (bid == 0) {
        scores[s] = won == 0 ? 50 : -50;
      } else if (won >= bid) {
        scores[s] = 10 * bid + (won - bid);
      } else {
        scores[s] = -10 * bid;
      }
    }

    int best = scores[0];
    int bestSeat = 0;
    bool tie = false;
    for (int s = 1; s < 4; s++) {
      if (scores[s] > best) {
        best = scores[s];
        bestSeat = s;
        tie = false;
      } else if (scores[s] == best) {
        tie = true;
      }
    }
    winnerIndex = tie ? null : bestSeat;
  }

  bool _isBossCard(PlayingCard card) {
    for (int r = card.aceHighRank + 1; r <= 14; r++) {
      final higherRank = r == 14 ? 1 : r;
      final higher = PlayingCard(suit: card.suit, rank: higherRank);
      if (!playedCards.contains(higher)) return false;
    }
    return true;
  }

  PlayingCard chooseBotCard(int seat, BotDifficulty difficulty) {
    final legal = legalCardsFor(seat);
    if (legal.length == 1) return legal.first;
    if (difficulty == BotDifficulty.easy) {
      return legal[_rng.nextInt(legal.length)];
    }

    final bid = bids[seat] ?? 1;
    final needTricks = tricksWon[seat] < bid;
    final isNil = bid == 0;

    if (currentTrick.isEmpty) {
      if (isNil || !needTricks) {
        // Lead lowest non-spade card to avoid taking tricks
        final sorted = List<PlayingCard>.from(legal)
          ..sort((a, b) => a.aceHighRank.compareTo(b.aceHighRank));
        return sorted.first;
      }

      // Need tricks: lead guaranteed boss cards first, else low card
      final bosses = legal.where(_isBossCard).toList()
        ..sort((a, b) => b.aceHighRank.compareTo(a.aceHighRank));
      if (bosses.isNotEmpty) return bosses.first;

      final nonSpades = legal.where((c) => c.suit != CardSuit.spades).toList();
      final pool = nonSpades.isNotEmpty ? nonSpades : legal;
      pool.sort((a, b) => a.aceHighRank.compareTo(b.aceHighRank));
      return pool.first;
    }

    final leadSuit = currentTrick.first.card.suit;
    int bestStrength = 0;
    for (final play in currentTrick) {
      final st = _trickStrength(play.card, leadSuit);
      if (st > bestStrength) bestStrength = st;
    }

    final winners = legal
        .where((c) => _trickStrength(c, leadSuit) > bestStrength)
        .toList()
      ..sort((a, b) =>
          _trickStrength(a, leadSuit).compareTo(_trickStrength(b, leadSuit)));
    final losers = legal
        .where((c) => _trickStrength(c, leadSuit) <= bestStrength)
        .toList()
      ..sort((a, b) => a.aceHighRank.compareTo(b.aceHighRank));

    if (isNil || (!needTricks && difficulty == BotDifficulty.superHard)) {
      // Duck with highest losing card to shed danger, else lowest card
      if (losers.isNotEmpty) {
        return difficulty == BotDifficulty.superHard ? losers.last : losers.first;
      }
      return winners.first;
    }

    if (needTricks && winners.isNotEmpty) {
      // Win with the cheapest winning card (or boss if mid-trick on Super Hard)
      if (difficulty == BotDifficulty.superHard && currentTrick.length < 3) {
        final followBoss = winners.where((c) => c.suit == leadSuit && _isBossCard(c));
        if (followBoss.isNotEmpty) return followBoss.first;
      }
      return winners.first;
    }

    // Can't win or don't need tricks -> play lowest card (saving Spades)
    final nonSpadeLosers =
        losers.where((c) => c.suit != CardSuit.spades).toList();
    if (nonSpadeLosers.isNotEmpty) return nonSpadeLosers.first;
    return losers.isNotEmpty ? losers.first : legal.first;
  }
}

/// 4-seat Spades screen with bidding phase, trump tricks, and Pass & Play / Bot AI.
class SpadesScreen extends StatefulWidget {
  const SpadesScreen({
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
  State<SpadesScreen> createState() => _SpadesScreenState();
}

class _SpadesScreenState extends State<SpadesScreen> {
  late SpadesEngine _engine;
  late String _sessionId;
  bool _vsBot = false;
  int _humanSeats = 1;
  BotDifficulty _difficulty = BotDifficulty.hard;
  BotDifficulty _nextDifficulty = BotDifficulty.hard;
  List<String> _playerNames = const <String>[];

  int _selectedBid = 3;
  int _elapsedSeconds = 0;
  bool _awaitingCurtain = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _stepTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    widget.cache.markGameOpened(GameId.spades);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _stepTimer?.cancel();
    super.dispose();
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    _vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.spades);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _humanSeats = _vsBot
        ? 1
        : (cfg?.playerCount ?? snap?.playerCount ?? 2).clamp(2, 4);

    _engine = SpadesEngine();
    _sessionId = 'spades_${DateTime.now().millisecondsSinceEpoch}';
    _selectedBid = 3;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _awaitingCurtain = _humanSeats > 1 && _isHumanSeat(_engine.currentSeat);
    _startClock();
    _scheduleNextStep();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      _elapsedSeconds++;
    });
  }

  void _restart({int? humanCount, bool? nextVsBot}) {
    _stepTimer?.cancel();
    setState(() {
      if (nextVsBot != null) _vsBot = nextVsBot;
      if (_vsBot) {
        _humanSeats = 1;
      } else if (humanCount != null) {
        _humanSeats = humanCount.clamp(2, 4);
      } else if (_humanSeats < 2) {
        _humanSeats = 2;
      }
      _difficulty = _nextDifficulty;
      _engine.reset();
      _sessionId = 'spades_${DateTime.now().millisecondsSinceEpoch}';
      _selectedBid = 3;
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
      _awaitingCurtain = _humanSeats > 1 && _isHumanSeat(_engine.currentSeat);
    });
    _scheduleNextStep();
  }

  bool _isHumanSeat(int seat) => seat < _humanSeats;

  String _seatName(int seat) {
    if (_isHumanSeat(seat)) {
      if (seat < _playerNames.length && _playerNames[seat].trim().isNotEmpty) {
        return _playerNames[seat].trim();
      }
      return 'Player ${seat + 1}';
    }
    return 'Bot $seat (${_difficulty.label})';
  }

  void _scheduleNextStep() {
    _stepTimer?.cancel();
    if (_engine.isFinished || _awaitingCurtain) return;

    if (_engine.awaitingTrickClear) {
      _stepTimer = Timer(const Duration(milliseconds: 950), () {
        if (!mounted) return;
        setState(() {
          final prevHumanLead =
              _humanSeats > 1 && _isHumanSeat(_engine.lastTrickWinner ?? 0);
          _engine.advanceAfterTrickResolution();
          if (_engine.isFinished) {
            _handleFinish();
            return;
          }
          if (prevHumanLead && _isHumanSeat(_engine.currentSeat)) {
            _awaitingCurtain = true;
          }
        });
        _scheduleNextStep();
      });
      return;
    }

    if (!_isHumanSeat(_engine.currentSeat)) {
      _stepTimer = Timer(const Duration(milliseconds: 520), () {
        if (!mounted ||
            _engine.isFinished ||
            _engine.awaitingTrickClear ||
            _isHumanSeat(_engine.currentSeat)) {
          return;
        }
        final seat = _engine.currentSeat;
        setState(() {
          if (_engine.phase == SpadesPhase.bidding) {
            final bid = _engine.chooseBotBid(seat, _difficulty);
            _engine.placeBid(seat, bid);
            ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
          } else {
            final card = _engine.chooseBotCard(seat, _difficulty);
            _engine.playCard(seat, card);
            ArcadeAudioService.instance.playSfx(
              card.suit == CardSuit.spades ? ArcadeSfx.capture : ArcadeSfx.move,
            );
          }
          if (!_engine.awaitingTrickClear &&
              _humanSeats > 1 &&
              _isHumanSeat(_engine.currentSeat)) {
            _awaitingCurtain = true;
          }
        });
        _scheduleNextStep();
      });
    }
  }

  Future<void> _handleFinish() async {
    _stepTimer?.cancel();
    setState(() => _showVictoryOverlay = true);
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
    );

    final isNewHigh = await widget.cache.recordResult(
      gameId: GameId.spades,
      sessionId: _sessionId,
      playerCount: 4,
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

  void _confirmHumanBid() {
    final seat = _engine.currentSeat;
    if (_engine.phase != SpadesPhase.bidding || !_isHumanSeat(seat)) return;
    setState(() {
      _engine.placeBid(seat, _selectedBid);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      if (_humanSeats > 1 && _isHumanSeat(_engine.currentSeat)) {
        _awaitingCurtain = true;
      }
    });
    _scheduleNextStep();
  }

  void _onHumanCardTap(PlayingCard card) {
    final seat = _engine.currentSeat;
    if (_engine.phase != SpadesPhase.playing ||
        _engine.awaitingTrickClear ||
        _awaitingCurtain ||
        !_isHumanSeat(seat)) {
      return;
    }
    if (!_engine.legalCardsFor(seat).contains(card)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }

    setState(() {
      _engine.playCard(seat, card);
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(
        card.suit == CardSuit.spades ? ArcadeSfx.capture : ArcadeSfx.move,
      );
      if (!_engine.awaitingTrickClear &&
          _humanSeats > 1 &&
          _isHumanSeat(_engine.currentSeat)) {
        _awaitingCurtain = true;
      }
    });
    _scheduleNextStep();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.spades);
    final activeSeat = _engine.currentSeat;
    final activeColor = ArcadeColors.playerColor(activeSeat);
    final viewSeat = _isHumanSeat(activeSeat) ? activeSeat : 0;
    final hand = _engine.hands[viewSeat];
    final legal = _engine.phase == SpadesPhase.playing &&
            _isHumanSeat(activeSeat) &&
            !_engine.awaitingTrickClear
        ? _engine.legalCardsFor(activeSeat)
        : const <PlayingCard>[];

    // During play show tricks won; on finish show final Spades score
    final hudValues = _engine.isFinished ? _engine.scores : _engine.tricksWon;

    final String banner;
    if (_engine.isFinished) {
      banner = _engine.winnerIndex == null
          ? 'Tie round in Spades!'
          : '${_seatName(_engine.winnerIndex!)} wins with ${_engine.scores[_engine.winnerIndex!]} pts!';
    } else if (_engine.phase == SpadesPhase.bidding) {
      banner = _isHumanSeat(activeSeat)
          ? 'Bidding: Choose your trick bid (0–13)'
          : '${_seatName(activeSeat)} is calculating bid...';
    } else if (_engine.awaitingTrickClear && _engine.lastTrickWinner != null) {
      banner =
          '${_seatName(_engine.lastTrickWinner!)} won Trick ${_engine.trickNumber}/13';
    } else if (!_isHumanSeat(activeSeat)) {
      banner =
          'Trick ${_engine.trickNumber}/13 · ${_seatName(activeSeat)} playing...';
    } else {
      banner =
          'Trick ${_engine.trickNumber}/13 · ${_engine.spadesBroken ? 'Spades Broken ♠' : 'Spades Trump ♠'}';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: List<String>.generate(4, _seatName),
      vsBot: _vsBot,
      onToggleBot: () => _restart(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restart(humanCount: c),
      activePlayer: activeSeat,
      playerCount: 4,
      scores: hudValues,
      scoreUnit: _engine.isFinished ? ' pts' : ' trk',
      statusBanner: banner,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.winnerIndex == null
          ? 'Tied at ${_engine.scores[0]} pts!'
          : '${_seatName(_engine.winnerIndex!)} hit ${_engine.tricksWon[_engine.winnerIndex!]}/${_engine.bids[_engine.winnerIndex!]} bid for ${_engine.scores[_engine.winnerIndex!]} pts!',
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
                    playerName: _seatName(activeSeat),
                    playerColor: activeColor,
                    prompt: _engine.phase == SpadesPhase.bidding
                        ? 'Inspect your hand and place your Spades bid (0–13).'
                        : 'Trick ${_engine.trickNumber}/13 · Your bid: ${_engine.bids[activeSeat]} (won ${_engine.tricksWon[activeSeat]}).',
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onReveal: () {
                      setState(() => _awaitingCurtain = false);
                      _scheduleNextStep();
                    },
                  ),
                ),
              )
            : Column(
                children: <Widget>[
                  // Bid & trick summary pills
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: List<Widget>.generate(4, (s) {
                      final color = ArcadeColors.playerColor(s);
                      final bidStr = _engine.bids[s]?.toString() ?? '?';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: s == activeSeat
                              ? color.withValues(alpha: 0.16)
                              : ArcadeColors.bgSurface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: s == activeSeat
                                ? color
                                : ArcadeColors.borderSubtle,
                          ),
                        ),
                        child: Text(
                          '${_seatName(s).split(' ').first}: ${_engine.tricksWon[s]}/$bidStr',
                          style: TextStyle(
                            color: s == activeSeat
                                ? color
                                : ArcadeColors.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 8),
                  if (_engine.phase == SpadesPhase.bidding)
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ArcadeColors.bgSurface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: activeColor.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  _isHumanSeat(activeSeat)
                                      ? '${_seatName(activeSeat).toUpperCase()} BID'
                                      : '${_seatName(activeSeat).toUpperCase()} BIDDING...',
                                  style: TextStyle(
                                    color: activeColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Make bid: +10×bid + overtricks · Miss: -10×bid · Nil (0): ±50',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 11.5,
                                  ),
                                ),
                                if (_isHumanSeat(activeSeat)) ...<Widget>[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: List<Widget>.generate(14, (b) {
                                      final sel = b == _selectedBid;
                                      return GestureDetector(
                                        onTap: () {
                                          ArcadeHaptics.tap(
                                              enabled: widget.cache.hapticsEnabled);
                                          setState(() => _selectedBid = b);
                                        },
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 140),
                                          width: 34,
                                          height: 34,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: sel
                                                ? activeColor
                                                : ArcadeColors.bgElevated,
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: sel
                                                  ? activeColor
                                                  : ArcadeColors.borderSubtle,
                                            ),
                                          ),
                                          child: Text(
                                            '$b',
                                            style: TextStyle(
                                              color: sel
                                                  ? ArcadeColors.bgDeep
                                                  : ArcadeColors.textPrimary,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                  const SizedBox(height: 12),
                                  ArcadeButton(
                                    label: 'LOCK BID ($_selectedBid)',
                                    icon: Icons.gavel_rounded,
                                    color: activeColor,
                                    compact: true,
                                    hapticsEnabled: widget.cache.hapticsEnabled,
                                    onPressed: _confirmHumanBid,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    _TrickTableWidget(
                      plays: _engine.currentTrick,
                      seatNames: List<String>.generate(4, _seatName),
                      winnerSeat: _engine.awaitingTrickClear
                          ? _engine.lastTrickWinner
                          : null,
                      centerLabel:
                          'TRICK ${_engine.trickNumber}/13\n♠ TRUMP',
                    ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_seatName(viewSeat).toUpperCase()} HAND (${hand.length})',
                      style: TextStyle(
                        color: ArcadeColors.playerColor(viewSeat),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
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
                          final canPlay = _engine.phase == SpadesPhase.playing &&
                              _isHumanSeat(activeSeat) &&
                              viewSeat == activeSeat &&
                              !_engine.awaitingTrickClear &&
                              legal.contains(card);
                          return Padding(
                            padding: EdgeInsets.only(
                              right: i < hand.length - 1 ? 6 : 0,
                            ),
                            child: PlayingCardView(
                              card: card,
                              width: 56,
                              height: 82,
                              highlighted: canPlay,
                              dimmed: _engine.phase == SpadesPhase.playing &&
                                  _isHumanSeat(activeSeat) &&
                                  !_engine.awaitingTrickClear &&
                                  !canPlay,
                              onTap: () => _onHumanCardTap(card),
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

class _TrickTableWidget extends StatelessWidget {
  const _TrickTableWidget({
    required this.plays,
    required this.seatNames,
    required this.centerLabel,
    this.winnerSeat,
  });

  final List<TrickPlay> plays;
  final List<String> seatNames;
  final String centerLabel;
  final int? winnerSeat;

  @override
  Widget build(BuildContext context) {
    TrickPlay? playForSeat(int seat) {
      for (final p in plays) {
        if (p.seat == seat) return p;
      }
      return null;
    }

    Widget seatSlot(int seat) {
      final play = playForSeat(seat);
      final color = ArcadeColors.playerColor(seat);
      final isWin = winnerSeat == seat;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            seatNames[seat].split(' ').first,
            style: TextStyle(
              color: isWin ? ArcadeColors.emerald : color,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          play != null
              ? PlayingCardView(
                  card: play.card,
                  width: 54,
                  height: 78,
                  highlighted: isWin,
                  accentColor: isWin ? ArcadeColors.emerald : color,
                )
              : Container(
                  width: 54,
                  height: 78,
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgElevated.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.25)),
                  ),
                ),
        ],
      );
    }

    return Expanded(
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                seatSlot(2), // Top seat
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    seatSlot(1), // Left seat
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: ArcadeColors.bgSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ArcadeColors.borderSubtle),
                      ),
                      child: Text(
                        centerLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    seatSlot(3), // Right seat
                  ],
                ),
                const SizedBox(height: 8),
                seatSlot(0), // Bottom seat
              ],
            ),
          ),
        ),
      ),
    );
  }
}
