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

// ---------------------------------------------------------------------------
// Shared Card Suite Helpers & Responsive Felt Containers
// ---------------------------------------------------------------------------

bool _isAceCard(PlayingCard c) => c.rank == 1 || c.rank == 14;

int _aceHighValue(PlayingCard c) => c.rank == 1 ? 14 : c.rank;

int _blackjackCardPoints(PlayingCard c) {
  if (_isAceCard(c)) return 11;
  if (c.rank >= 10) return 10;
  return c.rank;
}

int _rummyDeadwoodPoints(PlayingCard c) {
  if (_isAceCard(c)) return 1;
  if (c.rank >= 10) return 10;
  return c.rank;
}

int _thirtyOneCardPoints(PlayingCard c) {
  if (_isAceCard(c)) return 11;
  if (c.rank >= 10) return 10;
  return c.rank;
}

bool _isQueenOfClubs(PlayingCard c) =>
    c.suit == CardSuit.clubs && c.rank == 12;

class _CardTableFelt extends StatelessWidget {
  const _CardTableFelt({
    required this.accentColor,
    required this.child,
  });

  final Color accentColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 680),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ArcadeColors.bgBoard.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: accentColor.withValues(alpha: 0.28), width: 1.4),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accentColor.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.text,
    required this.color,
    this.icon = Icons.auto_awesome_rounded,
  });

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: ArcadeColors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PileStackWidget extends StatelessWidget {
  const _PileStackWidget({
    required this.label,
    required this.count,
    required this.accentColor,
    this.topCard,
    this.onTap,
    this.highlighted = false,
  });

  final String label;
  final int count;
  final Color accentColor;
  final PlayingCard? topCard;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (topCard != null)
          PlayingCardView(
            card: topCard!,
            width: 58,
            height: 82,
            highlighted: highlighted,
            accentColor: accentColor,
            onTap: onTap,
          )
        else
          GestureDetector(
            onTap: onTap,
            child: Container(
              width: 58,
              height: 82,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ArcadeColors.bgElevated.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.35),
                  width: 1.2,
                ),
              ),
              child: Text(
                'EMPTY',
                style: TextStyle(
                  color: ArcadeColors.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        const SizedBox(height: 5),
        Text(
          '$label ($count)',
          style: TextStyle(
            color: highlighted ? accentColor : ArcadeColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

String _playerDisplayName(
  int index, {
  required bool vsBot,
  required BotDifficulty difficulty,
  required List<String> playerNames,
  int playerCount = 2,
}) {
  if (vsBot && index > 0) {
    return playerCount <= 2 ? 'Bot (${difficulty.label})' : 'Bot $index';
  }
  if (index >= 0 && index < playerNames.length && playerNames[index].trim().isNotEmpty) {
    return playerNames[index].trim();
  }
  return 'Player ${index + 1}';
}

// ===========================================================================
// 1. WAR CARD GAME (Tactical 3-Card Hand War + 3-Card Burn Showdown)
// ===========================================================================

class _WarClashOutcome {
  const _WarClashOutcome({
    required this.p0Card,
    required this.p1Card,
    required this.warBurns0,
    required this.warBurns1,
    required this.warShowdown0,
    required this.warShowdown1,
    required this.winnerIndex,
    required this.potSize,
    required this.summary,
  });

  final PlayingCard p0Card;
  final PlayingCard p1Card;
  final List<PlayingCard> warBurns0;
  final List<PlayingCard> warBurns1;
  final PlayingCard? warShowdown0;
  final PlayingCard? warShowdown1;
  final int? winnerIndex;
  final int potSize;
  final String summary;
}

class _WarEngine {
  _WarEngine({required this.vsBot, math.Random? rng}) : _rng = rng ?? math.Random() {
    reset(nextVsBot: vsBot);
  }

  final math.Random _rng;
  bool vsBot;
  late List<List<PlayingCard>> drawPiles;
  late List<List<PlayingCard>> wonPiles;
  late List<List<PlayingCard>> hands;
  final List<PlayingCard> seenCards = <PlayingCard>[];

  int clashCount = 0;
  static const int maxClashes = 28;
  bool isFinished = false;
  int? winnerIndex;
  _WarClashOutcome? lastOutcome;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    final deck = DeckUtils.standardDeck(_rng, true);
    drawPiles = <List<PlayingCard>>[
      deck.sublist(0, 26),
      deck.sublist(26, 52),
    ];
    wonPiles = <List<PlayingCard>>[<PlayingCard>[], <PlayingCard>[]];
    hands = <List<PlayingCard>>[<PlayingCard>[], <PlayingCard>[]];
    seenCards.clear();
    clashCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastOutcome = null;
    _refillHand(0);
    _refillHand(1);
  }

  int totalCards(int player) =>
      drawPiles[player].length + wonPiles[player].length + hands[player].length;

  List<int> scores() => <int>[totalCards(0), totalCards(1)];

  PlayingCard? _drawOne(int player) {
    if (drawPiles[player].isEmpty && wonPiles[player].isNotEmpty) {
      drawPiles[player].addAll(wonPiles[player]);
      wonPiles[player].clear();
      drawPiles[player].shuffle(_rng);
    }
    if (drawPiles[player].isNotEmpty) {
      return drawPiles[player].removeAt(0);
    }
    return null;
  }

  void _refillHand(int player) {
    while (hands[player].length < 3) {
      final c = _drawOne(player);
      if (c == null) break;
      hands[player].add(c.copyWith(faceUp: true));
    }
  }

  PlayingCard? _pullForWar(int player) {
    final fromPile = _drawOne(player);
    if (fromPile != null) return fromPile;
    if (hands[player].isNotEmpty) {
      return hands[player].removeAt(0);
    }
    return null;
  }

  int chooseBotCard(BotDifficulty difficulty) {
    final hand = hands[1];
    if (hand.length <= 1) return 0;

    if (difficulty == BotDifficulty.easy) {
      return _rng.nextInt(hand.length);
    }

    final indexed = List<int>.generate(hand.length, (i) => i)
      ..sort((a, b) => _aceHighValue(hand[a]).compareTo(_aceHighValue(hand[b])));

    if (difficulty == BotDifficulty.hard) {
      // Tactical heuristic: play strongest when trailing, else mid card to conserve aces
      if (totalCards(1) < totalCards(0) - 3) {
        return indexed.last;
      }
      return indexed[indexed.length ~/ 2];
    }

    // Super Hard: count seen high cards (10..A = 20 total in standard deck)
    int seenHigh = 0;
    for (final c in seenCards) {
      if (_aceHighValue(c) >= 10) seenHigh++;
    }
    for (final c in hand) {
      if (_aceHighValue(c) >= 10) seenHigh++;
    }
    final remainingHigh = (20 - seenHigh).clamp(0, 20);
    final oppCards = totalCards(0).clamp(1, 52);
    final oppHighDensity = remainingHigh / oppCards;

    if (oppHighDensity < 0.28) {
      // Opponent unlikely to hold high cards: play mid-high card to win cheaply
      return indexed.length >= 2 ? indexed[1] : indexed.last;
    }
    if (totalCards(1) <= totalCards(0)) {
      return indexed.last;
    }
    // Opponent likely holding high cards while bot leads: bait with lowest unless bot has 2+ high cards
    final botHighCount = hand.where((c) => _aceHighValue(c) >= 11).length;
    if (botHighCount >= 2) return indexed.last;
    return indexed.first;
  }

  _WarClashOutcome resolveClash(int p0HandIdx, int p1HandIdx) {
    final c0 = hands[0].removeAt(p0HandIdx).copyWith(faceUp: true);
    final c1 = hands[1].removeAt(p1HandIdx).copyWith(faceUp: true);
    seenCards.addAll(<PlayingCard>[c0, c1]);

    final pot = <PlayingCard>[c0, c1];
    final burns0 = <PlayingCard>[];
    final burns1 = <PlayingCard>[];
    PlayingCard? show0;
    PlayingCard? show1;

    int cmp = _aceHighValue(c0).compareTo(_aceHighValue(c1));
    int? roundWinner;

    if (cmp > 0) {
      roundWinner = 0;
    } else if (cmp < 0) {
      roundWinner = 1;
    } else {
      // WAR! Up to 3 burn cards + 1 showdown card each
      for (int step = 0; step < 3; step++) {
        for (int b = 0; b < 3; b++) {
          final b0 = _pullForWar(0);
          if (b0 != null) {
            burns0.add(b0.copyWith(faceUp: false));
            pot.add(b0);
            seenCards.add(b0);
          }
          final b1 = _pullForWar(1);
          if (b1 != null) {
            burns1.add(b1.copyWith(faceUp: false));
            pot.add(b1);
            seenCards.add(b1);
          }
        }
        final s0 = _pullForWar(0) ?? show0;
        final s1 = _pullForWar(1) ?? show1;
        if (s0 != null && s0 != show0) {
          show0 = s0.copyWith(faceUp: true);
          pot.add(s0);
          seenCards.add(s0);
        }
        if (s1 != null && s1 != show1) {
          show1 = s1.copyWith(faceUp: true);
          pot.add(s1);
          seenCards.add(s1);
        }
        if (show0 == null && show1 == null) {
          roundWinner = null;
          break;
        }
        if (show0 == null) {
          roundWinner = 1;
          break;
        }
        if (show1 == null) {
          roundWinner = 0;
          break;
        }
        final warCmp = _aceHighValue(show0).compareTo(_aceHighValue(show1));
        if (warCmp > 0) {
          roundWinner = 0;
          break;
        } else if (warCmp < 0) {
          roundWinner = 1;
          break;
        }
      }
    }

    if (roundWinner != null) {
      wonPiles[roundWinner].addAll(pot);
    } else {
      // Split pot on double-exhaustion tie
      for (int i = 0; i < pot.length; i++) {
        wonPiles[i % 2].add(pot[i]);
      }
    }

    _refillHand(0);
    _refillHand(1);
    clashCount++;

    final t0 = totalCards(0);
    final t1 = totalCards(1);
    if (t0 == 0 || t1 == 0 || clashCount >= maxClashes) {
      isFinished = true;
      if (t0 > t1) {
        winnerIndex = 0;
      } else if (t1 > t0) {
        winnerIndex = 1;
      } else {
        winnerIndex = null;
      }
    }

    final String summary;
    if (burns0.isNotEmpty || burns1.isNotEmpty) {
      summary = roundWinner == null
          ? 'WAR TIE! ${pot.length} cards split!'
          : 'WAR! Player ${roundWinner + 1} sweeps ${pot.length} cards!';
    } else {
      summary = roundWinner == 0
          ? '${c0.label} beats ${c1.label}!'
          : '${c1.label} beats ${c0.label}!';
    }

    lastOutcome = _WarClashOutcome(
      p0Card: c0,
      p1Card: c1,
      warBurns0: burns0,
      warBurns1: burns1,
      warShowdown0: show0,
      warShowdown1: show1,
      winnerIndex: roundWinner,
      potSize: pot.length,
      summary: summary,
    );
    return lastOutcome!;
  }
}

class WarCardScreen extends StatefulWidget {
  const WarCardScreen({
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
  State<WarCardScreen> createState() => _WarCardScreenState();
}

class _WarCardScreenState extends State<WarCardScreen> {
  late _WarEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;

  int? _p0PendingIndex;
  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.warCard);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.warCard);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _WarEngine(vsBot: vsBot);
    _sessionId = 'war_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _p0PendingIndex = null;
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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
    super.dispose();
  }

  void _handleRestart({bool? nextVsBot}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'war_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _p0PendingIndex = null;
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
  }

  Future<void> _pickCard(int cardIndex) async {
    if (_engine.isFinished || _passCurtainVisible) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);

    if (_engine.vsBot) {
      final botIdx = _engine.chooseBotCard(_difficulty);
      final outcome = _engine.resolveClash(cardIndex, botIdx);
      await _afterClash(outcome);
      return;
    }

    // Pass & Play
    if (_p0PendingIndex == null) {
      setState(() {
        _p0PendingIndex = cardIndex;
        _passCurtainVisible = true;
      });
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    } else {
      final p0Idx = _p0PendingIndex!;
      _p0PendingIndex = null;
      final outcome = _engine.resolveClash(p0Idx, cardIndex);
      await _afterClash(outcome);
    }
  }

  Future<void> _afterClash(_WarClashOutcome outcome) async {
    if (outcome.warBurns0.isNotEmpty || outcome.warBurns1.isNotEmpty) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.capture);
    } else {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    }

    setState(() {
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.warCard,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.clashCount,
        scores: _engine.scores(),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.warCard);
    final activePlayer = (!_engine.vsBot && _p0PendingIndex != null) ? 1 : 0;
    final p0Name = _playerDisplayName(
      0,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    final p1Name = _playerDisplayName(
      1,
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );

    final status = _engine.isFinished
        ? 'War Complete!'
        : _engine.lastOutcome?.summary ??
            'Clash ${_engine.clashCount + 1}/${_WarEngine.maxClashes} · Pick 1 of 3 cards';

    return GameShell(
      meta: meta,
      activePlayer: activePlayer,
      playerCount: 2,
      scores: _engine.scores(),
      scoreUnit: 'cards',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.clashCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: status,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          'Final Card Count: ${_engine.totalCards(0)} vs ${_engine.totalCards(1)}',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: p1Name,
                  playerColor: ArcadeColors.playerColor(1),
                  prompt: '$p0Name locked in a card. Choose your clash card secretly.',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    // Top opponent area
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '$p1Name · ${_engine.totalCards(1)} cards',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ArcadeColors.playerColor(1),
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Clash ${_engine.clashCount}/${_WarEngine.maxClashes}',
                          style: const TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.center,
                      children: _engine.hands[1]
                          .map(
                            (c) => PlayingCardView(
                              card: c.copyWith(faceUp: false),
                              width: 50,
                              height: 70,
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 14),
                    // Arena clash area
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ArcadeColors.bgElevated.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: ArcadeColors.borderSubtle),
                      ),
                      child: _engine.lastOutcome == null
                          ? Column(
                              children: const <Widget>[
                                Icon(Icons.bolt_rounded,
                                    color: ArcadeColors.amber, size: 28),
                                SizedBox(height: 6),
                                Text(
                                  'Tap a card in your 3-card hand below to clash!',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            )
                          : _buildClashDisplay(_engine.lastOutcome!, p0Name, p1Name),
                    ),
                    const SizedBox(height: 14),
                    // Active human hand
                    Text(
                      activePlayer == 0
                          ? '$p0Name — Pick a tactical card'
                          : '$p1Name — Pick a tactical card',
                      style: TextStyle(
                        color: ArcadeColors.playerColor(activePlayer),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: List<Widget>.generate(
                        _engine.hands[activePlayer].length,
                        (i) {
                          final card = _engine.hands[activePlayer][i];
                          return PlayingCardView(
                            card: card,
                            width: 64,
                            height: 92,
                            accentColor: ArcadeColors.playerColor(activePlayer),
                            onTap: _engine.isFinished ? null : () => _pickCard(i),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildClashDisplay(
    _WarClashOutcome outcome,
    String p0Name,
    String p1Name,
  ) {
    final isWar = outcome.warBurns0.isNotEmpty || outcome.warBurns1.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _InfoBanner(
          text: outcome.summary,
          color: isWar ? ArcadeColors.coral : ArcadeColors.amber,
          icon: isWar ? Icons.local_fire_department_rounded : Icons.style_rounded,
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[
            Column(
              children: <Widget>[
                Text(
                  p0Name,
                  style: TextStyle(
                    color: ArcadeColors.playerColor(0),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                PlayingCardView(
                  card: outcome.p0Card,
                  width: 58,
                  height: 82,
                  highlighted: outcome.winnerIndex == 0 && !isWar,
                ),
              ],
            ),
            Text(
              isWar ? 'WAR!' : 'VS',
              style: TextStyle(
                color: isWar ? ArcadeColors.coral : ArcadeColors.textMuted,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            Column(
              children: <Widget>[
                Text(
                  p1Name,
                  style: TextStyle(
                    color: ArcadeColors.playerColor(1),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                PlayingCardView(
                  card: outcome.p1Card,
                  width: 58,
                  height: 82,
                  highlighted: outcome.winnerIndex == 1 && !isWar,
                ),
              ],
            ),
          ],
        ),
        if (isWar &&
            (outcome.warShowdown0 != null || outcome.warShowdown1 != null)) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            '3-Card Burn Showdown (+${outcome.potSize} pot)',
            style: const TextStyle(
              color: ArcadeColors.coral,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              if (outcome.warShowdown0 != null)
                PlayingCardView(
                  card: outcome.warShowdown0!,
                  width: 52,
                  height: 74,
                  highlighted: outcome.winnerIndex == 0,
                ),
              if (outcome.warShowdown1 != null)
                PlayingCardView(
                  card: outcome.warShowdown1!,
                  width: 52,
                  height: 74,
                  highlighted: outcome.winnerIndex == 1,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ===========================================================================
// 2. GO FISH (2–4P Pass & Play or vs Bots, Rank Memory AI)
// ===========================================================================

class _GoFishEngine {
  _GoFishEngine({
    required this.playerCount,
    required this.vsBot,
    math.Random? rng,
  }) : _rng = rng ?? math.Random() {
    reset(nextPlayerCount: playerCount, nextVsBot: vsBot);
  }

  final math.Random _rng;
  int playerCount;
  bool vsBot;

  late List<List<PlayingCard>> hands;
  late List<List<int>> books;
  late List<PlayingCard> ocean;
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  String lastMessage = 'Select an opponent and a rank from your hand to ask!';

  // Bot memory structures: player -> set of ranks recently asked / known
  final Map<int, Set<int>> knownHasRank = <int, Set<int>>{};
  final Map<int, Set<int>> knownMissingRank = <int, Set<int>>{};
  final List<({int asker, int target, int rank})> askLog =
      <({int asker, int target, int rank})>[];

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;

    final deck = DeckUtils.standardDeck(_rng, true);
    final dealEach = playerCount == 2 ? 7 : 5;
    hands = List<List<PlayingCard>>.generate(playerCount, (_) => <PlayingCard>[]);
    books = List<List<int>>.generate(playerCount, (_) => <int>[]);
    knownHasRank.clear();
    knownMissingRank.clear();
    askLog.clear();

    int idx = 0;
    for (int r = 0; r < dealEach; r++) {
      for (int p = 0; p < playerCount; p++) {
        hands[p].add(deck[idx++]);
      }
    }
    ocean = deck.sublist(idx);
    for (int p = 0; p < playerCount; p++) {
      _extractBooks(p);
      hands[p] = DeckUtils.sortByRank(hands[p]);
    }
    currentPlayer = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastMessage = 'Tap a rank in your hand to ask an opponent!';
    _checkFinished();
  }

  List<int> scores() => books.map((b) => b.length).toList();

  void _extractBooks(int player) {
    final counts = <int, List<PlayingCard>>{};
    for (final c in hands[player]) {
      counts.putIfAbsent(c.rank, () => <PlayingCard>[]).add(c);
    }
    for (final entry in counts.entries) {
      if (entry.value.length == 4) {
        books[player].add(entry.key);
        hands[player].removeWhere((c) => c.rank == entry.key);
        for (final s in knownHasRank.values) {
          s.remove(entry.key);
        }
      }
    }
  }

  void _refillIfEmpty(int player) {
    if (hands[player].isEmpty && ocean.isNotEmpty) {
      hands[player].add(ocean.removeAt(0));
      _extractBooks(player);
    }
  }

  void _advanceTurn() {
    for (int step = 1; step <= playerCount; step++) {
      final candidate = (currentPlayer + step) % playerCount;
      _refillIfEmpty(candidate);
      if (hands[candidate].isNotEmpty) {
        currentPlayer = candidate;
        return;
      }
    }
  }

  void _checkFinished() {
    final totalBooks = books.fold<int>(0, (sum, b) => sum + b.length);
    final anyCards = hands.any((h) => h.isNotEmpty) || ocean.isNotEmpty;
    if (totalBooks >= 13 || !anyCards) {
      isFinished = true;
      int bestScore = -1;
      int? bestPlayer;
      bool tie = false;
      for (int p = 0; p < playerCount; p++) {
        final s = books[p].length;
        if (s > bestScore) {
          bestScore = s;
          bestPlayer = p;
          tie = false;
        } else if (s == bestScore) {
          tie = true;
        }
      }
      winnerIndex = tie ? null : bestPlayer;
    }
  }

  /// Returns true if the current player keeps their turn!
  bool askRank({
    required int targetPlayer,
    required int rank,
    required String Function(int) nameOf,
  }) {
    if (isFinished || targetPlayer == currentPlayer) return false;
    moveCount++;

    askLog.add((asker: currentPlayer, target: targetPlayer, rank: rank));
    knownHasRank.putIfAbsent(currentPlayer, () => <int>{}).add(rank);
    knownMissingRank[currentPlayer]?.remove(rank);

    final matches = hands[targetPlayer].where((c) => c.rank == rank).toList();
    final rankText = DeckUtils.rankLabel(rank);

    if (matches.isNotEmpty) {
      hands[targetPlayer].removeWhere((c) => c.rank == rank);
      hands[currentPlayer].addAll(matches);
      knownHasRank[targetPlayer]?.remove(rank);
      knownMissingRank.putIfAbsent(targetPlayer, () => <int>{}).add(rank);

      final beforeBooks = books[currentPlayer].length;
      _extractBooks(currentPlayer);
      hands[currentPlayer] = DeckUtils.sortByRank(hands[currentPlayer]);
      _refillIfEmpty(targetPlayer);
      _refillIfEmpty(currentPlayer);

      final gotBook = books[currentPlayer].length > beforeBooks;
      lastMessage =
          '${nameOf(currentPlayer)} took ${matches.length}× $rankText from ${nameOf(targetPlayer)}'
          '${gotBook ? ' & completed a BOOK!' : '! Go again!'}';
      _checkFinished();
      return !isFinished;
    }

    // Go Fish!
    knownMissingRank.putIfAbsent(targetPlayer, () => <int>{}).add(rank);
    if (ocean.isNotEmpty) {
      final drawn = ocean.removeAt(0);
      hands[currentPlayer].add(drawn);
      final beforeBooks = books[currentPlayer].length;
      _extractBooks(currentPlayer);
      hands[currentPlayer] = DeckUtils.sortByRank(hands[currentPlayer]);
      final gotBook = books[currentPlayer].length > beforeBooks;

      if (drawn.rank == rank) {
        lastMessage =
            'Go Fish! ${nameOf(currentPlayer)} drew $rankText — Lucky Catch! Go again!';
        _checkFinished();
        return !isFinished;
      }
      lastMessage =
          '${nameOf(targetPlayer)} said "Go Fish!" for $rankText. ${nameOf(currentPlayer)} drew from Ocean'
          '${gotBook ? ' & completed a BOOK!' : '.'}';
    } else {
      lastMessage = '${nameOf(targetPlayer)} had no $rankText (Ocean empty).';
    }

    _checkFinished();
    if (!isFinished) {
      _advanceTurn();
    }
    return false;
  }

  ({int target, int rank}) chooseBotAsk(BotDifficulty difficulty) {
    final bot = currentPlayer;
    final myRanks = hands[bot].map((c) => c.rank).toSet().toList();
    final validTargets = <int>[
      for (int p = 0; p < playerCount; p++)
        if (p != bot && hands[p].isNotEmpty) p,
    ];
    if (validTargets.isEmpty) {
      return (target: (bot + 1) % playerCount, rank: myRanks.first);
    }

    if (difficulty == BotDifficulty.easy) {
      return (
        target: validTargets[_rng.nextInt(validTargets.length)],
        rank: myRanks[_rng.nextInt(myRanks.length)],
      );
    }

    final rankCounts = <int, int>{};
    for (final c in hands[bot]) {
      rankCounts[c.rank] = (rankCounts[c.rank] ?? 0) + 1;
    }

    if (difficulty == BotDifficulty.hard) {
      // Remember last 4 asks
      final recent = askLog.length > 4 ? askLog.sublist(askLog.length - 4) : askLog;
      for (final entry in recent.reversed) {
        if (entry.asker != bot &&
            validTargets.contains(entry.asker) &&
            myRanks.contains(entry.rank)) {
          return (target: entry.asker, rank: entry.rank);
        }
      }
      // Prefer rank with most cards, avoid recently missing target
      myRanks.sort((a, b) => (rankCounts[b] ?? 0).compareTo(rankCounts[a] ?? 0));
      for (final r in myRanks) {
        final nonMissing = validTargets
            .where((t) => !(knownMissingRank[t]?.contains(r) ?? false))
            .toList();
        if (nonMissing.isNotEmpty) {
          return (
            target: nonMissing[_rng.nextInt(nonMissing.length)],
            rank: r,
          );
        }
      }
      return (
        target: validTargets[_rng.nextInt(validTargets.length)],
        rank: myRanks.first,
      );
    }

    // Super Hard: full memory lookup prioritizing 3-card then 2-card sets
    myRanks.sort((a, b) => (rankCounts[b] ?? 0).compareTo(rankCounts[a] ?? 0));
    for (final r in myRanks) {
      for (final t in validTargets) {
        if (knownHasRank[t]?.contains(r) ?? false) {
          return (target: t, rank: r);
        }
      }
    }
    for (final r in myRanks) {
      final candidates = validTargets
          .where((t) => !(knownMissingRank[t]?.contains(r) ?? false))
          .toList();
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) => hands[b].length.compareTo(hands[a].length));
        return (target: candidates.first, rank: r);
      }
    }
    return (target: validTargets.first, rank: myRanks.first);
  }
}

class GoFishScreen extends StatefulWidget {
  const GoFishScreen({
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
  State<GoFishScreen> createState() => _GoFishScreenState();
}

class _GoFishScreenState extends State<GoFishScreen> {
  late _GoFishEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  int _selectedTarget = 1;
  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.goFish);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    final pCount = cfg?.playerCount ?? snap?.playerCount ?? (vsBot ? 2 : 2);
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.goFish);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _GoFishEngine(playerCount: pCount, vsBot: vsBot);
    _sessionId = 'gofish_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _selectedTarget = 1 % _engine.playerCount;
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        playerCount: _engine.playerCount,
      );

  void _ensureValidTarget() {
    if (_selectedTarget == _engine.currentPlayer ||
        _engine.hands[_selectedTarget].isEmpty) {
      for (int p = 0; p < _engine.playerCount; p++) {
        if (p != _engine.currentPlayer && _engine.hands[p].isNotEmpty) {
          _selectedTarget = p;
          return;
        }
      }
      _selectedTarget = (_engine.currentPlayer + 1) % _engine.playerCount;
    }
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer > 0) {
      _botTimer = Timer(const Duration(milliseconds: 700), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer == 0) return;
        final move = _engine.chooseBotAsk(_difficulty);
        _executeAsk(move.target, move.rank, fromBot: true);
      });
    }
  }

  Future<void> _executeAsk(int target, int rank, {bool fromBot = false}) async {
    if (_engine.isFinished || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;

    final prevPlayer = _engine.currentPlayer;
    final keptTurn = _engine.askRank(
      targetPlayer: target,
      rank: rank,
      nameOf: _nameOf,
    );

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      keptTurn ? ArcadeSfx.score : ArcadeSfx.flip,
    );

    setState(() {
      _ensureValidTarget();
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      } else if (!_engine.vsBot && _engine.currentPlayer != prevPlayer) {
        _passCurtainVisible = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.goFish,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.scores(),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextPlayerCount: nextPlayerCount, nextVsBot: nextVsBot);
      _sessionId = 'gofish_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _ensureValidTarget();
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.goFish);
    final active = _engine.currentPlayer;
    final activeHand = _engine.hands[active];

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: _engine.playerCount,
      scores: _engine.scores(),
      scoreUnit: 'books',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onChangePlayerCount: (count) => _handleRestart(nextPlayerCount: count),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: _engine.lastMessage,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: List<String>.generate(
        _engine.playerCount,
        (i) => '${_nameOf(i)}: ${_engine.books[i].length} books',
      ).join(' · '),
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: _nameOf(active),
                  playerColor: ArcadeColors.playerColor(active),
                  prompt: 'Your turn! Tap to view your cards and ask an opponent.',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    // Opponents selector row
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: List<Widget>.generate(_engine.playerCount, (p) {
                        if (p == active) return const SizedBox.shrink();
                        final isTarget = p == _selectedTarget;
                        final pColor = ArcadeColors.playerColor(p);
                        final hasCards = _engine.hands[p].isNotEmpty;
                        return GestureDetector(
                          onTap: hasCards
                              ? () => setState(() => _selectedTarget = p)
                              : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isTarget
                                  ? pColor.withValues(alpha: 0.2)
                                  : ArcadeColors.bgElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isTarget ? pColor : ArcadeColors.borderSubtle,
                                width: isTarget ? 1.8 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  _nameOf(p),
                                  style: TextStyle(
                                    color: pColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  '${_engine.hands[p].length} cards · ${_engine.books[p].length} books',
                                  style: const TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        _PileStackWidget(
                          label: 'Ocean',
                          count: _engine.ocean.length,
                          accentColor: ArcadeColors.cyan,
                          topCard: _engine.ocean.isNotEmpty
                              ? _engine.ocean.first.copyWith(faceUp: false)
                              : null,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: _InfoBanner(
                            text: _engine.lastMessage,
                            color: ArcadeColors.cyan,
                            icon: Icons.water_rounded,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_engine.books[active].isNotEmpty) ...<Widget>[
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: _engine.books[active]
                            .map(
                              (r) => Chip(
                                label: Text(
                                  'Book ${DeckUtils.rankLabel(r)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                backgroundColor:
                                    ArcadeColors.emerald.withValues(alpha: 0.2),
                                side: BorderSide(
                                  color: ArcadeColors.emerald.withValues(alpha: 0.5),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      _engine.vsBot && active > 0
                          ? '${_nameOf(active)} is thinking...'
                          : '${_nameOf(active)} — Tap any card to ask ${_nameOf(_selectedTarget)}',
                      style: TextStyle(
                        color: ArcadeColors.playerColor(active),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: activeHand.map((c) {
                        final isHumanTurn = !(_engine.vsBot && active > 0);
                        return PlayingCardView(
                          card: c.copyWith(faceUp: isHumanTurn),
                          width: 50,
                          height: 72,
                          accentColor: ArcadeColors.playerColor(active),
                          onTap: isHumanTurn && !_engine.isFinished
                              ? () => _executeAsk(_selectedTarget, c.rank)
                              : null,
                        );
                      }).toList(),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 3. OLD MAID (2–4P Pass & Play or vs Bots, Queen of Clubs Trap)
// ===========================================================================

class _OldMaidEngine {
  _OldMaidEngine({
    required this.playerCount,
    required this.vsBot,
    math.Random? rng,
  }) : _rng = rng ?? math.Random() {
    reset(nextPlayerCount: playerCount, nextVsBot: vsBot);
  }

  final math.Random _rng;
  int playerCount;
  bool vsBot;

  late List<List<PlayingCard>> hands;
  late List<int> pairCounts;
  final Set<int> escapedPlayers = <int>{};
  int currentPlayer = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  int? loserIndex;
  String lastMessage = 'Draw 1 card from your neighbor to make pairs!';
  int? lastQueenRecipient;

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;

    // Keep Queen of Clubs, remove the other 3 Queens -> 49 cards (24 pairs + Old Maid)
    final deck = DeckUtils.standardDeck(_rng, true)
        .where((c) => c.rank != 12 || _isQueenOfClubs(c))
        .toList();
    hands = List<List<PlayingCard>>.generate(playerCount, (_) => <PlayingCard>[]);
    pairCounts = List<int>.filled(playerCount, 0);
    escapedPlayers.clear();

    for (int i = 0; i < deck.length; i++) {
      hands[i % playerCount].add(deck[i]);
    }
    for (int p = 0; p < playerCount; p++) {
      _discardPairs(p);
      hands[p].shuffle(_rng);
      if (hands[p].isEmpty) escapedPlayers.add(p);
    }

    currentPlayer = _firstActivePlayer(0);
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    loserIndex = null;
    lastQueenRecipient = null;
    lastMessage = 'Pairs auto-discarded! Draw 1 hidden card from your neighbor.';
    _checkFinished();
  }

  int _firstActivePlayer(int start) {
    for (int i = 0; i < playerCount; i++) {
      final p = (start + i) % playerCount;
      if (!escapedPlayers.contains(p) && hands[p].isNotEmpty) return p;
    }
    return 0;
  }

  int neighborIndexFor(int player) {
    for (int step = 1; step < playerCount; step++) {
      final prev = (player - step + playerCount) % playerCount;
      if (!escapedPlayers.contains(prev) && hands[prev].isNotEmpty) {
        return prev;
      }
    }
    return (player + 1) % playerCount;
  }

  int _discardPairs(int player) {
    final byRank = <int, List<PlayingCard>>{};
    for (final c in hands[player]) {
      byRank.putIfAbsent(c.rank, () => <PlayingCard>[]).add(c);
    }
    int formed = 0;
    final kept = <PlayingCard>[];
    for (final entry in byRank.entries) {
      final cards = entry.value;
      while (cards.length >= 2) {
        cards.removeLast();
        cards.removeLast();
        formed++;
      }
      kept.addAll(cards);
    }
    hands[player] = kept;
    pairCounts[player] += formed;
    if (hands[player].isEmpty) {
      escapedPlayers.add(player);
    }
    return formed;
  }

  void shuffleHand(int player) {
    hands[player].shuffle(_rng);
  }

  void _checkFinished() {
    final active = <int>[
      for (int p = 0; p < playerCount; p++)
        if (!escapedPlayers.contains(p) && hands[p].isNotEmpty) p,
    ];
    if (active.length <= 1) {
      isFinished = true;
      loserIndex = active.isNotEmpty ? active.first : null;
      int bestPairs = -1;
      int? bestEscaped;
      for (int p = 0; p < playerCount; p++) {
        if (p == loserIndex) continue;
        if (pairCounts[p] > bestPairs) {
          bestPairs = pairCounts[p];
          bestEscaped = p;
        }
      }
      winnerIndex = bestEscaped;
      if (loserIndex != null) {
        lastMessage = 'Player ${loserIndex! + 1} is stuck with the Queen of Clubs!';
      }
    }
  }

  int chooseBotDrawIndex(BotDifficulty difficulty) {
    final neighbor = neighborIndexFor(currentPlayer);
    final len = hands[neighbor].length;
    if (len <= 1) return 0;
    if (difficulty == BotDifficulty.easy) {
      return _rng.nextInt(len);
    }
    if (difficulty == BotDifficulty.hard) {
      // Slightly prefer middle cards over ends
      return len >= 3 ? 1 + _rng.nextInt(len - 2) : _rng.nextInt(len);
    }
    // Super Hard: if neighbor just received Queen at end or holds Queen, avoid index 0/last
    if (lastQueenRecipient == neighbor && len >= 3) {
      return 1 + _rng.nextInt(len - 2);
    }
    return _rng.nextInt(len);
  }

  void drawFromNeighbor(
    int cardIndex, {
    required String Function(int) nameOf,
  }) {
    if (isFinished) return;
    final neighbor = neighborIndexFor(currentPlayer);
    if (cardIndex < 0 || cardIndex >= hands[neighbor].length) return;

    moveCount++;
    final picked = hands[neighbor].removeAt(cardIndex);
    if (hands[neighbor].isEmpty) {
      escapedPlayers.add(neighbor);
    }

    hands[currentPlayer].add(picked);
    if (_isQueenOfClubs(picked)) {
      lastQueenRecipient = currentPlayer;
    }

    final formed = _discardPairs(currentPlayer);
    if (_isQueenOfClubs(picked) && hands[currentPlayer].length > 1) {
      // Bot or system keeps hand lively
      hands[currentPlayer].shuffle(_rng);
    }

    if (formed > 0) {
      lastMessage =
          '${nameOf(currentPlayer)} drew from ${nameOf(neighbor)} and paired ${picked.rankLabel}!';
    } else if (_isQueenOfClubs(picked)) {
      lastMessage =
          '${nameOf(currentPlayer)} drew from ${nameOf(neighbor)}... Uh oh, no pair!';
    } else {
      lastMessage =
          '${nameOf(currentPlayer)} drew a card from ${nameOf(neighbor)} (no pair yet).';
    }

    _checkFinished();
    if (!isFinished) {
      currentPlayer = _firstActivePlayer((currentPlayer + 1) % playerCount);
    }
  }
}

class OldMaidScreen extends StatefulWidget {
  const OldMaidScreen({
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
  State<OldMaidScreen> createState() => _OldMaidScreenState();
}

class _OldMaidScreenState extends State<OldMaidScreen> {
  late _OldMaidEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.oldMaid);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    final pCount = cfg?.playerCount ?? snap?.playerCount ?? (vsBot ? 3 : 2);
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.oldMaid);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _OldMaidEngine(playerCount: pCount, vsBot: vsBot);
    _sessionId = 'oldmaid_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        playerCount: _engine.playerCount,
      );

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer > 0) {
      _botTimer = Timer(const Duration(milliseconds: 680), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer == 0) return;
        final idx = _engine.chooseBotDrawIndex(_difficulty);
        _drawCard(idx, fromBot: true);
      });
    }
  }

  Future<void> _drawCard(int idx, {bool fromBot = false}) async {
    if (_engine.isFinished || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;

    final prev = _engine.currentPlayer;
    final beforePairs = _engine.pairCounts[prev];
    _engine.drawFromNeighbor(idx, nameOf: _nameOf);

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      _engine.pairCounts[prev] > beforePairs ? ArcadeSfx.score : ArcadeSfx.flip,
    );

    setState(() {
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      } else if (!_engine.vsBot && _engine.currentPlayer != prev) {
        _passCurtainVisible = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.oldMaid,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.pairCounts,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextPlayerCount: nextPlayerCount, nextVsBot: nextVsBot);
      _sessionId = 'oldmaid_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.oldMaid);
    final active = _engine.currentPlayer;
    final neighbor = _engine.neighborIndexFor(active);
    final isHumanTurn = !(_engine.vsBot && active > 0);

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: _engine.playerCount,
      scores: _engine.pairCounts,
      scoreUnit: 'pairs',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onChangePlayerCount: (count) => _handleRestart(nextPlayerCount: count),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: _engine.lastMessage,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: _engine.loserIndex != null
          ? '${_nameOf(_engine.loserIndex!)} held the Queen of Clubs!'
          : 'Match finished!',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: _nameOf(active),
                  playerColor: ArcadeColors.playerColor(active),
                  prompt: 'Draw 1 hidden card from ${_nameOf(neighbor)}.',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: List<Widget>.generate(_engine.playerCount, (p) {
                        final safe = _engine.escapedPlayers.contains(p);
                        final color = ArcadeColors.playerColor(p);
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: safe
                                ? ArcadeColors.emerald.withValues(alpha: 0.16)
                                : ArcadeColors.bgElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: p == active
                                  ? color
                                  : safe
                                      ? ArcadeColors.emerald
                                      : ArcadeColors.borderSubtle,
                            ),
                          ),
                          child: Text(
                            safe
                                ? '${_nameOf(p)} · SAFE!'
                                : '${_nameOf(p)} · ${_engine.hands[p].length} left',
                            style: TextStyle(
                              color: safe ? ArcadeColors.emerald : color,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                    _InfoBanner(
                      text: _engine.lastMessage,
                      color: ArcadeColors.violet,
                      icon: Icons.style_rounded,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isHumanTurn && !_engine.isFinished
                          ? 'Draw 1 hidden card from ${_nameOf(neighbor)}:'
                          : '${_nameOf(active)} is drawing from ${_nameOf(neighbor)}...',
                      style: TextStyle(
                        color: ArcadeColors.playerColor(neighbor),
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: List<Widget>.generate(
                        _engine.hands[neighbor].length,
                        (i) => PlayingCardView(
                          card: _engine.hands[neighbor][i].copyWith(faceUp: false),
                          width: 48,
                          height: 68,
                          accentColor: ArcadeColors.coral,
                          onTap: isHumanTurn && !_engine.isFinished
                              ? () => _drawCard(i)
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${_nameOf(active)} Hand (${_engine.hands[active].length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ArcadeColors.playerColor(active),
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        if (isHumanTurn && !_engine.isFinished) ...<Widget>[
                          const SizedBox(width: 8),
                          ArcadeButton(
                            label: 'SHUFFLE',
                            icon: Icons.shuffle_rounded,
                            color: ArcadeColors.violet,
                            compact: true,
                            outlined: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: () {
                              setState(() => _engine.shuffleHand(active));
                            },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: _engine.hands[active]
                          .map(
                            (c) => PlayingCardView(
                              card: c.copyWith(faceUp: isHumanTurn),
                              width: 48,
                              height: 68,
                              highlighted: isHumanTurn && _isQueenOfClubs(c),
                              accentColor: _isQueenOfClubs(c)
                                  ? ArcadeColors.coral
                                  : ArcadeColors.cyan,
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 4. GIN RUMMY (2P Optimal Sets/Runs Solver, Knock <= 10, Gin, Undercut)
// ===========================================================================

class _RummyMeldSolution {
  const _RummyMeldSolution({
    required this.melds,
    required this.deadwood,
    required this.deadwoodPoints,
  });

  final List<List<PlayingCard>> melds;
  final List<PlayingCard> deadwood;
  final int deadwoodPoints;

  Set<String> get meldedIds => <String>{
        for (final m in melds)
          for (final c in m) c.id,
      };
}

abstract final class _RummySolver {
  static _RummyMeldSolution solve(List<PlayingCard> cards) {
    final candidates = _generateAllMelds(cards);
    final totalPoints =
        cards.fold<int>(0, (sum, c) => sum + _rummyDeadwoodPoints(c));

    int bestSaved = 0;
    List<List<PlayingCard>> bestMelds = const <List<PlayingCard>>[];

    final cardBitIndex = <String, int>{
      for (int i = 0; i < cards.length; i++) cards[i].id: i,
    };

    final candidateMasks = candidates.map((m) {
      int mask = 0;
      int pts = 0;
      for (final c in m) {
        mask |= 1 << cardBitIndex[c.id]!;
        pts += _rummyDeadwoodPoints(c);
      }
      return (meld: m, mask: mask, pts: pts);
    }).toList();

    void search(int idx, int usedMask, int savedPts, List<List<PlayingCard>> chosen) {
      if (savedPts > bestSaved) {
        bestSaved = savedPts;
        bestMelds = List<List<PlayingCard>>.from(chosen);
      }
      for (int i = idx; i < candidateMasks.length; i++) {
        final item = candidateMasks[i];
        if ((usedMask & item.mask) == 0) {
          chosen.add(item.meld);
          search(i + 1, usedMask | item.mask, savedPts + item.pts, chosen);
          chosen.removeLast();
        }
      }
    }

    search(0, 0, 0, <List<PlayingCard>>[]);

    final melded = <String>{
      for (final m in bestMelds)
        for (final c in m) c.id,
    };
    final deadwood = cards.where((c) => !melded.contains(c.id)).toList();
    return _RummyMeldSolution(
      melds: bestMelds,
      deadwood: deadwood,
      deadwoodPoints: totalPoints - bestSaved,
    );
  }

  static List<List<PlayingCard>> _generateAllMelds(List<PlayingCard> cards) {
    final result = <List<PlayingCard>>[];

    // Sets (3 or 4 of a rank)
    final byRank = <int, List<PlayingCard>>{};
    for (final c in cards) {
      byRank.putIfAbsent(c.rank, () => <PlayingCard>[]).add(c);
    }
    for (final group in byRank.values) {
      if (group.length >= 3) {
        if (group.length == 3) {
          result.add(group);
        } else {
          result.add(group);
          for (int skip = 0; skip < 4; skip++) {
            result.add(<PlayingCard>[
              for (int i = 0; i < 4; i++)
                if (i != skip) group[i],
            ]);
          }
        }
      }
    }

    // Runs (3+ consecutive same suit, Ace = 1..13)
    final bySuit = <CardSuit, List<PlayingCard>>{};
    for (final c in cards) {
      bySuit.putIfAbsent(c.suit, () => <PlayingCard>[]).add(c);
    }
    for (final group in bySuit.values) {
      group.sort((a, b) => a.rank.compareTo(b.rank));
      for (int start = 0; start < group.length; start++) {
        final run = <PlayingCard>[group[start]];
        for (int next = start + 1; next < group.length; next++) {
          if (group[next].rank == run.last.rank + 1) {
            run.add(group[next]);
            if (run.length >= 3) {
              result.add(List<PlayingCard>.from(run));
            }
          } else {
            break;
          }
        }
      }
    }
    return result;
  }
}

enum _RummyPhase { draw, discard, roundEnd, finished }

class _RummyEngine {
  _RummyEngine({required this.vsBot, math.Random? rng}) : _rng = rng ?? math.Random() {
    reset(nextVsBot: vsBot);
  }

  final math.Random _rng;
  bool vsBot;
  static const int targetMatchScore = 50;

  late List<List<PlayingCard>> hands;
  late List<PlayingCard> stock;
  late List<PlayingCard> discardPile;
  List<int> matchScores = <int>[0, 0];
  final Set<int> opponentPickedRanks = <int>{};

  int currentPlayer = 0;
  int handNumber = 1;
  int moveCount = 0;
  _RummyPhase phase = _RummyPhase.draw;
  String? justPickedDiscardId;
  String statusMessage = 'Draw from Stock or Discard.';
  String roundSummary = '';
  int? winnerIndex;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    matchScores = <int>[0, 0];
    handNumber = 1;
    moveCount = 0;
    winnerIndex = null;
    startNewHand(dealer: 1);
  }

  void startNewHand({int? dealer}) {
    final deck = DeckUtils.standardDeck(_rng, true);
    hands = <List<PlayingCard>>[
      DeckUtils.sortBySuitAndRank(deck.sublist(0, 10), aceHigh: false),
      DeckUtils.sortBySuitAndRank(deck.sublist(10, 20), aceHigh: false),
    ];
    discardPile = <PlayingCard>[deck[20]];
    stock = deck.sublist(21);
    opponentPickedRanks.clear();
    currentPlayer = dealer == null ? 0 : (1 - dealer);
    phase = _RummyPhase.draw;
    justPickedDiscardId = null;
    roundSummary = '';
    statusMessage = 'Hand $handNumber: Draw from Stock or Discard.';
  }

  bool get isFinished => phase == _RummyPhase.finished;

  _RummyMeldSolution solutionFor(int player) => _RummySolver.solve(hands[player]);

  bool canKnockAfterDiscarding(int player, int cardIndex) {
    if (hands[player].length != 11) return false;
    final remaining = <PlayingCard>[
      for (int i = 0; i < hands[player].length; i++)
        if (i != cardIndex) hands[player][i],
    ];
    return _RummySolver.solve(remaining).deadwoodPoints <= 10;
  }

  void drawFromStock() {
    if (phase != _RummyPhase.draw) return;
    if (stock.length <= 2 && discardPile.length > 1) {
      final top = discardPile.removeLast();
      stock.addAll(discardPile);
      discardPile.clear();
      discardPile.add(top);
      stock.shuffle(_rng);
    }
    if (stock.isEmpty) {
      _endStockDraw();
      return;
    }
    final card = stock.removeAt(0);
    hands[currentPlayer].add(card);
    hands[currentPlayer] =
        DeckUtils.sortBySuitAndRank(hands[currentPlayer], aceHigh: false);
    justPickedDiscardId = null;
    phase = _RummyPhase.discard;
    moveCount++;
    statusMessage = 'Player ${currentPlayer + 1} drew from Stock. Select 1 card to discard.';
  }

  void drawFromDiscard() {
    if (phase != _RummyPhase.draw || discardPile.isEmpty) return;
    final card = discardPile.removeLast();
    if (currentPlayer == 0) {
      opponentPickedRanks.add(card.rank);
    }
    hands[currentPlayer].add(card);
    hands[currentPlayer] =
        DeckUtils.sortBySuitAndRank(hands[currentPlayer], aceHigh: false);
    justPickedDiscardId = card.id;
    phase = _RummyPhase.discard;
    moveCount++;
    statusMessage =
        'Player ${currentPlayer + 1} picked ${card.label}. Discard a different card.';
  }

  bool discardCard(int index, {bool knock = false}) {
    if (phase != _RummyPhase.discard) return false;
    if (index < 0 || index >= hands[currentPlayer].length) return false;
    final chosen = hands[currentPlayer][index];
    if (chosen.id == justPickedDiscardId && hands[currentPlayer].length > 1) {
      return false;
    }
    if (knock && !canKnockAfterDiscarding(currentPlayer, index)) {
      return false;
    }

    hands[currentPlayer].removeAt(index);
    discardPile.add(chosen);
    justPickedDiscardId = null;
    moveCount++;

    if (knock) {
      _resolveKnock(currentPlayer);
      return true;
    }

    if (stock.length <= 2) {
      _endStockDraw();
      return true;
    }

    currentPlayer = 1 - currentPlayer;
    phase = _RummyPhase.draw;
    statusMessage = 'Player ${currentPlayer + 1}: Draw from Stock or Discard.';
    return true;
  }

  void _endStockDraw() {
    phase = _RummyPhase.roundEnd;
    roundSummary = 'Stock exhausted! Hand $handNumber ends in a draw (0 pts).';
    statusMessage = roundSummary;
  }

  void _resolveKnock(int knocker) {
    final defender = 1 - knocker;
    final kSol = _RummySolver.solve(hands[knocker]);
    var dSol = _RummySolver.solve(hands[defender]);

    final isGin = kSol.deadwoodPoints == 0;
    int defenderPts = dSol.deadwoodPoints;

    // Layoff defender's deadwood cards onto knocker's melds if not Gin
    if (!isGin && dSol.deadwood.isNotEmpty) {
      defenderPts = _applyLayoffs(kSol.melds, dSol.deadwood);
    }

    if (isGin) {
      final pts = 25 + defenderPts;
      matchScores[knocker] += pts;
      roundSummary =
          'GIN! Player ${knocker + 1} scores +$pts (25 Gin + $defenderPts deadwood)!';
    } else if (kSol.deadwoodPoints < defenderPts) {
      final pts = defenderPts - kSol.deadwoodPoints;
      matchScores[knocker] += pts;
      roundSummary =
          'Player ${knocker + 1} knocks (${kSol.deadwoodPoints} vs $defenderPts) -> +$pts pts!';
    } else {
      final pts = 25 + (kSol.deadwoodPoints - defenderPts);
      matchScores[defender] += pts;
      roundSummary =
          'UNDERCUT! Player ${defender + 1} defends ($defenderPts vs ${kSol.deadwoodPoints}) -> +$pts pts!';
    }

    if (matchScores[0] >= targetMatchScore || matchScores[1] >= targetMatchScore) {
      phase = _RummyPhase.finished;
      if (matchScores[0] > matchScores[1]) {
        winnerIndex = 0;
      } else if (matchScores[1] > matchScores[0]) {
        winnerIndex = 1;
      } else {
        winnerIndex = null;
      }
      statusMessage = roundSummary;
    } else {
      phase = _RummyPhase.roundEnd;
      statusMessage = roundSummary;
    }
  }

  int _applyLayoffs(List<List<PlayingCard>> knockerMelds, List<PlayingCard> dDead) {
    final meldsCopy = knockerMelds.map((m) => List<PlayingCard>.from(m)).toList();
    final remaining = List<PlayingCard>.from(dDead);
    bool changed = true;
    while (changed) {
      changed = false;
      for (int i = remaining.length - 1; i >= 0; i--) {
        final card = remaining[i];
        bool laidOff = false;
        for (final meld in meldsCopy) {
          final isSet = meld.every((c) => c.rank == meld.first.rank);
          if (isSet && meld.length < 4 && card.rank == meld.first.rank) {
            meld.add(card);
            laidOff = true;
            break;
          }
          if (!isSet && card.suit == meld.first.suit) {
            meld.sort((a, b) => a.rank.compareTo(b.rank));
            if (card.rank == meld.first.rank - 1 || card.rank == meld.last.rank + 1) {
              meld.add(card);
              laidOff = true;
              break;
            }
          }
        }
        if (laidOff) {
          remaining.removeAt(i);
          changed = true;
        }
      }
    }
    return remaining.fold<int>(0, (sum, c) => sum + _rummyDeadwoodPoints(c));
  }

  bool botShouldTakeDiscard(BotDifficulty difficulty) {
    if (discardPile.isEmpty) return false;
    final top = discardPile.last;
    if (difficulty == BotDifficulty.easy) {
      return _rng.nextDouble() < 0.28;
    }
    final currentPts = _RummySolver.solve(hands[1]).deadwoodPoints;
    final withTop = <PlayingCard>[...hands[1], top];
    int bestAfterDiscard = 999;
    for (int i = 0; i < withTop.length; i++) {
      if (withTop[i].id == top.id) continue;
      final sub = <PlayingCard>[
        for (int j = 0; j < withTop.length; j++)
          if (j != i) withTop[j],
      ];
      final pts = _RummySolver.solve(sub).deadwoodPoints;
      if (pts < bestAfterDiscard) bestAfterDiscard = pts;
    }
    final gain = currentPts - bestAfterDiscard;
    return difficulty == BotDifficulty.hard ? gain >= 3 : gain >= 2;
  }

  ({int index, bool knock}) botChooseDiscard(BotDifficulty difficulty) {
    final hand = hands[1];
    final validIndices = <int>[
      for (int i = 0; i < hand.length; i++)
        if (hand[i].id != justPickedDiscardId) i,
    ];
    if (validIndices.isEmpty) return (index: 0, knock: false);

    if (difficulty == BotDifficulty.easy) {
      int worstIdx = validIndices.first;
      int maxPts = -1;
      final meldedIds = _RummySolver.solve(hand).meldedIds;
      for (final i in validIndices) {
        final pts = meldedIds.contains(hand[i].id)
            ? 0
            : _rummyDeadwoodPoints(hand[i]);
        if (pts > maxPts) {
          maxPts = pts;
          worstIdx = i;
        }
      }
      return (index: worstIdx, knock: canKnockAfterDiscarding(1, worstIdx));
    }

    int bestIdx = validIndices.first;
    int bestDeadwood = 999;
    double bestTieScore = -999.0;

    for (final i in validIndices) {
      final candidate = hand[i];
      final remaining = <PlayingCard>[
        for (int j = 0; j < hand.length; j++)
          if (j != i) hand[j],
      ];
      final sol = _RummySolver.solve(remaining);
      double tieScore = -sol.deadwoodPoints.toDouble();

      if (difficulty == BotDifficulty.superHard) {
        // Reward keeping 2-card partial sets or suited connectors
        for (int a = 0; a < sol.deadwood.length; a++) {
          for (int b = a + 1; b < sol.deadwood.length; b++) {
            final ca = sol.deadwood[a];
            final cb = sol.deadwood[b];
            if (ca.rank == cb.rank) tieScore += 1.6;
            if (ca.suit == cb.suit && (ca.rank - cb.rank).abs() <= 2) {
              tieScore += 1.4;
            }
          }
        }
        // Penalize discarding ranks opponent picked earlier
        if (opponentPickedRanks.contains(candidate.rank)) {
          tieScore -= 3.5;
        }
      }

      if (sol.deadwoodPoints < bestDeadwood ||
          (sol.deadwoodPoints == bestDeadwood && tieScore > bestTieScore)) {
        bestDeadwood = sol.deadwoodPoints;
        bestTieScore = tieScore;
        bestIdx = i;
      }
    }

    final bool shouldKnock;
    if (bestDeadwood == 0) {
      shouldKnock = true;
    } else if (difficulty == BotDifficulty.hard) {
      shouldKnock = bestDeadwood <= 8;
    } else {
      // Super Hard holds out for Gin if deadwood is 1..3 and stock is still large
      shouldKnock = bestDeadwood <= 5 && (bestDeadwood > 3 || stock.length < 12);
    }

    return (
      index: bestIdx,
      knock: shouldKnock && bestDeadwood <= 10,
    );
  }
}

class RummyScreen extends StatefulWidget {
  const RummyScreen({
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
  State<RummyScreen> createState() => _RummyScreenState();
}

class _RummyScreenState extends State<RummyScreen> {
  late _RummyEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  int? _selectedCardIdx;
  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.rummy);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.rummy);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _RummyEngine(vsBot: vsBot);
    _sessionId = 'rummy_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _selectedCardIdx = null;
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot &&
        !_engine.isFinished &&
        _engine.phase != _RummyPhase.roundEnd &&
        _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 620), () {
        if (!mounted || _engine.currentPlayer != 1) return;
        if (_engine.phase == _RummyPhase.draw) {
          if (_engine.botShouldTakeDiscard(_difficulty)) {
            _drawDiscard(fromBot: true);
          } else {
            _drawStock(fromBot: true);
          }
        } else if (_engine.phase == _RummyPhase.discard) {
          final decision = _engine.botChooseDiscard(_difficulty);
          _discardSelected(decision.index, knock: decision.knock, fromBot: true);
        }
      });
    }
  }

  void _drawStock({bool fromBot = false}) {
    if (_engine.phase != _RummyPhase.draw || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _selectedCardIdx = null;
      _engine.drawFromStock();
    });
    _maybeTriggerBot();
  }

  void _drawDiscard({bool fromBot = false}) {
    if (_engine.phase != _RummyPhase.draw || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      _selectedCardIdx = null;
      _engine.drawFromDiscard();
    });
    _maybeTriggerBot();
  }

  Future<void> _discardSelected(
    int idx, {
    bool knock = false,
    bool fromBot = false,
  }) async {
    if (_engine.phase != _RummyPhase.discard || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;

    final prevPlayer = _engine.currentPlayer;
    final ok = _engine.discardCard(idx, knock: knock);
    if (!ok) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(knock ? ArcadeSfx.score : ArcadeSfx.move);

    setState(() {
      _selectedCardIdx = null;
      if (_engine.isFinished) {
        _showVictoryOverlay = true;
      } else if (!_engine.vsBot &&
          _engine.phase == _RummyPhase.draw &&
          _engine.currentPlayer != prevPlayer) {
        _passCurtainVisible = true;
      }
    });

    if (_engine.isFinished) {
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.rummy,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.matchScores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  void _nextHand() {
    setState(() {
      _engine.handNumber++;
      _engine.startNewHand(dealer: _engine.handNumber % 2);
      _selectedCardIdx = null;
      _passCurtainVisible = false;
    });
    _maybeTriggerBot();
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'rummy_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedCardIdx = null;
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.rummy);
    final active = _engine.currentPlayer;
    final isHumanTurn = !(_engine.vsBot && active == 1);
    final sol = _engine.solutionFor(active);
    final meldedIds = sol.meldedIds;
    final canKnock = _engine.phase == _RummyPhase.discard &&
        _selectedCardIdx != null &&
        _engine.canKnockAfterDiscarding(active, _selectedCardIdx!);

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: 2,
      scores: _engine.matchScores,
      scoreUnit: 'pts',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: _engine.statusMessage,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          'First to ${_RummyEngine.targetMatchScore} pts · Final: ${_engine.matchScores[0]} - ${_engine.matchScores[1]}',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: _nameOf(active),
                  playerColor: ArcadeColors.playerColor(active),
                  prompt: 'Your turn! Draw from Stock or Discard.',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _InfoBanner(
                      text: _engine.phase == _RummyPhase.roundEnd
                          ? _engine.roundSummary
                          : 'Hand ${_engine.handNumber} (Goal ${_RummyEngine.targetMatchScore} pts) · ${_engine.statusMessage}',
                      color: ArcadeColors.emerald,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        _PileStackWidget(
                          label: 'Stock',
                          count: _engine.stock.length,
                          accentColor: ArcadeColors.cyan,
                          highlighted:
                              isHumanTurn && _engine.phase == _RummyPhase.draw,
                          topCard: _engine.stock.isNotEmpty
                              ? _engine.stock.first.copyWith(faceUp: false)
                              : null,
                          onTap: isHumanTurn && _engine.phase == _RummyPhase.draw
                              ? _drawStock
                              : null,
                        ),
                        const SizedBox(width: 24),
                        _PileStackWidget(
                          label: 'Discard',
                          count: _engine.discardPile.length,
                          accentColor: ArcadeColors.amber,
                          highlighted:
                              isHumanTurn && _engine.phase == _RummyPhase.draw,
                          topCard: _engine.discardPile.isNotEmpty
                              ? _engine.discardPile.last
                              : null,
                          onTap: isHumanTurn && _engine.phase == _RummyPhase.draw
                              ? _drawDiscard
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_engine.phase == _RummyPhase.roundEnd) ...<Widget>[
                      _buildHandReveal(0),
                      const SizedBox(height: 8),
                      _buildHandReveal(1),
                      const SizedBox(height: 12),
                      ArcadeButton(
                        label: 'NEXT HAND',
                        icon: Icons.play_arrow_rounded,
                        color: ArcadeColors.emerald,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _nextHand,
                      ),
                    ] else ...<Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${_nameOf(active)} Hand',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ArcadeColors.playerColor(active),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ArcadeColors.bgElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: ArcadeColors.borderSubtle),
                            ),
                            child: Text(
                              isHumanTurn
                                  ? 'Deadwood: ${sol.deadwoodPoints} · Melds: ${sol.melds.length}'
                                  : 'Thinking...',
                              style: TextStyle(
                                color: sol.deadwoodPoints <= 10 && isHumanTurn
                                    ? ArcadeColors.emerald
                                    : ArcadeColors.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 5,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List<Widget>.generate(
                          _engine.hands[active].length,
                          (i) {
                            final card = _engine.hands[active][i];
                            final inMeld = isHumanTurn && meldedIds.contains(card.id);
                            final isSelected = _selectedCardIdx == i;
                            return PlayingCardView(
                              card: card.copyWith(faceUp: isHumanTurn),
                              width: 48,
                              height: 70,
                              selected: isSelected,
                              highlighted: inMeld && !isSelected,
                              accentColor: inMeld
                                  ? ArcadeColors.emerald
                                  : ArcadeColors.amber,
                              onTap: isHumanTurn && _engine.phase == _RummyPhase.discard
                                  ? () {
                                      setState(() {
                                        _selectedCardIdx =
                                            _selectedCardIdx == i ? null : i;
                                      });
                                    }
                                  : null,
                            );
                          },
                        ),
                      ),
                      if (isHumanTurn &&
                          _engine.phase == _RummyPhase.discard) ...<Widget>[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: <Widget>[
                            ArcadeButton(
                              label: 'DISCARD',
                              icon: Icons.arrow_upward_rounded,
                              color: ArcadeColors.amber,
                              compact: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: _selectedCardIdx != null
                                  ? () => _discardSelected(_selectedCardIdx!)
                                  : null,
                            ),
                            ArcadeButton(
                              label: canKnock &&
                                      _RummySolver.solve(<PlayingCard>[
                                            for (int j = 0;
                                                j < _engine.hands[active].length;
                                                j++)
                                              if (j != _selectedCardIdx)
                                                _engine.hands[active][j],
                                          ]).deadwoodPoints ==
                                          0
                                  ? 'GIN!'
                                  : 'KNOCK',
                              icon: Icons.gavel_rounded,
                              color: ArcadeColors.emerald,
                              compact: true,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: canKnock
                                  ? () => _discardSelected(
                                        _selectedCardIdx!,
                                        knock: true,
                                      )
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHandReveal(int player) {
    final sol = _engine.solutionFor(player);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '${_nameOf(player)} (Deadwood: ${sol.deadwoodPoints})',
          style: TextStyle(
            color: ArcadeColors.playerColor(player),
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: _engine.hands[player]
              .map(
                (c) => PlayingCardView(
                  card: c,
                  width: 40,
                  height: 58,
                  highlighted: sol.meldedIds.contains(c.id),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

// ===========================================================================
// 5. BLACKJACK 21 (5 Rounds, Bet 10/25/50, Hit/Stand/Double, Hi-Lo Counter Bot)
// ===========================================================================

enum _BjPhase { betting, playing, roundEnd, finished }

class _BlackjackEngine {
  _BlackjackEngine({required this.vsBot, math.Random? rng}) : _rng = rng ?? math.Random() {
    reset(nextVsBot: vsBot);
  }

  final math.Random _rng;
  bool vsBot;
  static const int totalRounds = 5;
  static const int startingChips = 200;

  late List<PlayingCard> shoe;
  List<int> chips = <int>[startingChips, startingChips];
  List<int> bets = <int>[25, 25];
  List<bool> betsLocked = <bool>[false, false];
  List<List<PlayingCard>> hands = <List<PlayingCard>>[<PlayingCard>[], <PlayingCard>[]];
  List<PlayingCard> dealerHand = <PlayingCard>[];

  int round = 1;
  int currentPlayer = 0;
  int moveCount = 0;
  int runningCount = 0; // Hi-Lo card count across shoe
  _BjPhase phase = _BjPhase.betting;
  String statusMessage = 'Round 1/5: Place your bet (10, 25, or 50)!';
  List<String> roundNotes = <String>['', ''];
  int? winnerIndex;

  void reset({bool? nextVsBot}) {
    if (nextVsBot != null) vsBot = nextVsBot;
    _buildShoe();
    chips = <int>[startingChips, startingChips];
    round = 1;
    moveCount = 0;
    winnerIndex = null;
    _prepareBetting();
  }

  void _buildShoe() {
    shoe = <PlayingCard>[
      ...DeckUtils.standardDeck(_rng, true),
      ...DeckUtils.standardDeck(_rng, true),
    ]..shuffle(_rng);
    runningCount = 0;
  }

  PlayingCard _drawVisible() {
    if (shoe.length < 15) _buildShoe();
    final c = shoe.removeAt(0);
    // Hi-Lo count: 2..6 => +1, 7..9 => 0, 10..A => -1
    if (c.rank >= 2 && c.rank <= 6) {
      runningCount++;
    } else if (_isAceCard(c) || c.rank >= 10) {
      runningCount--;
    }
    return c;
  }

  double get trueCount {
    final decksLeft = (shoe.length / 52.0).clamp(0.5, 2.0);
    return runningCount / decksLeft;
  }

  void _prepareBetting() {
    for (int p = 0; p < 2; p++) {
      if (chips[p] < 10) chips[p] = 10; // Free minimum rebuy so match completes 5 rounds
    }
    bets = <int>[25.clamp(10, chips[0]), 25.clamp(10, chips[1])];
    betsLocked = <bool>[false, false];
    hands = <List<PlayingCard>>[<PlayingCard>[], <PlayingCard>[]];
    dealerHand = <PlayingCard>[];
    roundNotes = <String>['', ''];
    currentPlayer = 0;
    phase = _BjPhase.betting;
    statusMessage = 'Round $round/$totalRounds: Place your bet!';
  }

  static ({int total, bool isSoft, bool isBust, bool isBlackjack}) evaluateHand(
    List<PlayingCard> cards,
  ) {
    int sum = 0;
    int aces = 0;
    for (final c in cards) {
      if (_isAceCard(c)) {
        aces++;
        sum += 11;
      } else {
        sum += _blackjackCardPoints(c);
      }
    }
    while (sum > 21 && aces > 0) {
      sum -= 10;
      aces--;
    }
    return (
      total: sum,
      isSoft: aces > 0,
      isBust: sum > 21,
      isBlackjack: cards.length == 2 && sum == 21,
    );
  }

  int chooseBotBet(BotDifficulty difficulty) {
    final bank = chips[1];
    if (difficulty == BotDifficulty.easy) {
      final choices = <int>[10, 25].where((b) => b <= bank).toList();
      return choices.isEmpty ? bank : choices[_rng.nextInt(choices.length)];
    }
    if (difficulty == BotDifficulty.hard) {
      if (bank >= 25) return 25;
      return 10.clamp(1, bank);
    }
    // Super Hard Hi-Lo bet spread
    final tc = trueCount;
    if (tc >= 1.5 && bank >= 50) return 50;
    if (tc >= 0.0 && bank >= 25) return 25;
    return 10.clamp(1, bank);
  }

  void lockBet(int player, int amount) {
    if (phase != _BjPhase.betting) return;
    final clamped = amount.clamp(10, chips[player]);
    bets[player] = clamped;
    betsLocked[player] = true;
    moveCount++;

    if (vsBot && !betsLocked[1]) {
      // Wait for caller or auto-bet
      return;
    }

    if (betsLocked[0] && betsLocked[1]) {
      _dealRound();
    } else {
      currentPlayer = 1 - player;
      statusMessage = 'Player ${currentPlayer + 1}: Place your bet!';
    }
  }

  void _dealRound() {
    for (int p = 0; p < 2; p++) {
      chips[p] -= bets[p];
      hands[p] = <PlayingCard>[_drawVisible(), _drawVisible()];
    }
    dealerHand = <PlayingCard>[
      _drawVisible(),
      _drawVisible().copyWith(faceUp: false),
    ];
    phase = _BjPhase.playing;
    currentPlayer = 0;

    if (evaluateHand(hands[0]).isBlackjack) {
      _advanceAfterPlayerStand();
    } else {
      statusMessage = 'Round $round: Player 1 — Hit, Stand, or Double Down!';
    }
  }

  bool canDoubleDown(int player) =>
      phase == _BjPhase.playing &&
      currentPlayer == player &&
      hands[player].length == 2 &&
      chips[player] >= bets[player];

  void hit() {
    if (phase != _BjPhase.playing) return;
    hands[currentPlayer].add(_drawVisible());
    moveCount++;
    final eval = evaluateHand(hands[currentPlayer]);
    if (eval.isBust || eval.total == 21) {
      _advanceAfterPlayerStand();
    }
  }

  void doubleDown() {
    if (!canDoubleDown(currentPlayer)) return;
    chips[currentPlayer] -= bets[currentPlayer];
    bets[currentPlayer] *= 2;
    hands[currentPlayer].add(_drawVisible());
    moveCount++;
    _advanceAfterPlayerStand();
  }

  void stand() {
    if (phase != _BjPhase.playing) return;
    moveCount++;
    _advanceAfterPlayerStand();
  }

  void _advanceAfterPlayerStand() {
    if (currentPlayer == 0) {
      currentPlayer = 1;
      if (evaluateHand(hands[1]).isBlackjack) {
        _resolveDealer();
      } else {
        statusMessage = vsBot
            ? 'Rival Bot is playing...'
            : 'Round $round: Player 2 — Hit, Stand, or Double Down!';
      }
    } else {
      _resolveDealer();
    }
  }

  void _resolveDealer() {
    dealerHand = dealerHand.map((c) => c.copyWith(faceUp: true)).toList();
    while (evaluateHand(dealerHand).total < 17) {
      dealerHand.add(_drawVisible());
    }
    final dealerEval = evaluateHand(dealerHand);

    for (int p = 0; p < 2; p++) {
      final pEval = evaluateHand(hands[p]);
      if (pEval.isBust) {
        roundNotes[p] = 'Bust (-${bets[p]})';
      } else if (pEval.isBlackjack && !dealerEval.isBlackjack) {
        final win = (bets[p] * 2.5).round();
        chips[p] += win;
        roundNotes[p] = 'Blackjack! (+${win - bets[p]})';
      } else if (dealerEval.isBust || pEval.total > dealerEval.total) {
        chips[p] += bets[p] * 2;
        roundNotes[p] = 'Win (+${bets[p]})';
      } else if (pEval.total == dealerEval.total) {
        chips[p] += bets[p];
        roundNotes[p] = 'Push (0)';
      } else {
        roundNotes[p] = 'Dealer wins (-${bets[p]})';
      }
    }

    if (round >= totalRounds) {
      phase = _BjPhase.finished;
      if (chips[0] > chips[1]) {
        winnerIndex = 0;
      } else if (chips[1] > chips[0]) {
        winnerIndex = 1;
      } else {
        winnerIndex = null;
      }
      statusMessage = '5 Rounds Complete! Dealer had ${dealerEval.total}.';
    } else {
      phase = _BjPhase.roundEnd;
      statusMessage = 'Dealer: ${dealerEval.total}${dealerEval.isBust ? " (BUST)" : ""}';
    }
  }

  void nextRound() {
    if (phase != _BjPhase.roundEnd) return;
    round++;
    _prepareBetting();
  }

  /// Returns 'hit', 'stand', or 'double'
  String chooseBotAction(BotDifficulty difficulty) {
    final eval = evaluateHand(hands[1]);
    final dealerUp = _blackjackCardPoints(dealerHand.first);

    if (difficulty == BotDifficulty.easy) {
      if (eval.total < 15) return 'hit';
      return 'stand';
    }

    // Basic Strategy
    if (canDoubleDown(1)) {
      if (eval.total == 11 ||
          (eval.total == 10 && dealerUp < 10) ||
          (eval.total == 9 && dealerUp >= 3 && dealerUp <= 6)) {
        return 'double';
      }
      if (difficulty == BotDifficulty.superHard &&
          eval.total == 10 &&
          trueCount >= 1.5) {
        return 'double';
      }
    }

    if (eval.isSoft) {
      if (eval.total <= 17) return 'hit';
      if (eval.total == 18 && dealerUp >= 9) return 'hit';
      return 'stand';
    }

    if (eval.total <= 11) return 'hit';
    if (eval.total == 12) return (dealerUp >= 4 && dealerUp <= 6) ? 'stand' : 'hit';
    if (eval.total >= 13 && eval.total <= 16) {
      // Super Hard Hi-Lo deviation: stand 16 vs 10 when count >= 0
      if (difficulty == BotDifficulty.superHard &&
          eval.total == 16 &&
          dealerUp == 10 &&
          trueCount >= 0) {
        return 'stand';
      }
      return dealerUp <= 6 ? 'stand' : 'hit';
    }
    return 'stand';
  }
}

class BlackjackScreen extends StatefulWidget {
  const BlackjackScreen({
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
  State<BlackjackScreen> createState() => _BlackjackScreenState();
}

class _BlackjackScreenState extends State<BlackjackScreen> {
  late _BlackjackEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.blackjack);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.blackjack);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _BlackjackEngine(vsBot: vsBot);
    _sessionId = 'bj_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.phase == _BjPhase.finished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );

  void _placeBet(int amount) {
    if (_engine.phase != _BjPhase.betting) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      final actor = _engine.currentPlayer;
      _engine.lockBet(actor, amount);
      if (_engine.vsBot && !_engine.betsLocked[1]) {
        _engine.lockBet(1, _engine.chooseBotBet(_difficulty));
      }
    });
    _maybeTriggerBot();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot &&
        _engine.phase == _BjPhase.playing &&
        _engine.currentPlayer == 1) {
      _botTimer = Timer(const Duration(milliseconds: 620), () {
        if (!mounted ||
            _engine.phase != _BjPhase.playing ||
            _engine.currentPlayer != 1) {
          return;
        }
        final act = _engine.chooseBotAction(_difficulty);
        if (act == 'double') {
          _actDouble(fromBot: true);
        } else if (act == 'hit') {
          _actHit(fromBot: true);
        } else {
          _actStand(fromBot: true);
        }
      });
    }
  }

  Future<void> _checkEnd() async {
    if (_engine.phase == _BjPhase.finished) {
      setState(() => _showVictoryOverlay = true);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.blackjack,
        sessionId: _sessionId,
        playerCount: 2,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.chips,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  void _actHit({bool fromBot = false}) {
    if (_engine.phase != _BjPhase.playing) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() => _engine.hit());
    _checkEnd();
  }

  void _actDouble({bool fromBot = false}) {
    if (!_engine.canDoubleDown(_engine.currentPlayer)) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() => _engine.doubleDown());
    _checkEnd();
  }

  void _actStand({bool fromBot = false}) {
    if (_engine.phase != _BjPhase.playing) return;
    if (_engine.vsBot && _engine.currentPlayer == 1 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() => _engine.stand());
    _checkEnd();
  }

  void _handleRestart({bool? nextVsBot}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextVsBot: nextVsBot);
      _sessionId = 'bj_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.blackjack);
    final isFinished = _engine.phase == _BjPhase.finished;
    final dealerEval = _BlackjackEngine.evaluateHand(
      _engine.dealerHand.where((c) => c.faceUp).toList(),
    );

    return GameShell(
      meta: meta,
      activePlayer: _engine.currentPlayer,
      playerCount: 2,
      scores: _engine.chips,
      scoreUnit: 'chips',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: _engine.statusMessage,
      isFinished: isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary:
          '5-Round Bankroll: ${_nameOf(0)} ${_engine.chips[0]} vs ${_nameOf(1)} ${_engine.chips[1]}',
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Round ${_engine.round}/${_BlackjackEngine.totalRounds}',
                    style: const TextStyle(
                      color: ArcadeColors.amber,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    'Hi-Lo Count: ${_engine.runningCount >= 0 ? "+" : ""}${_engine.runningCount}',
                    style: const TextStyle(
                      color: ArcadeColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_engine.dealerHand.isNotEmpty) ...<Widget>[
                Text(
                  'HOUSE DEALER · ${dealerEval.total}${dealerEval.isSoft ? " (Soft)" : ""}',
                  style: const TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  alignment: WrapAlignment.center,
                  children: _engine.dealerHand
                      .map((c) => PlayingCardView(card: c, width: 50, height: 72))
                      .toList(),
                ),
                const SizedBox(height: 12),
              ],
              if (_engine.phase == _BjPhase.betting) ...<Widget>[
                _InfoBanner(
                  text: '${_nameOf(_engine.currentPlayer)}: Choose bet (10 / 25 / 50)',
                  color: ArcadeColors.amber,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <int>[10, 25, 50].map((amt) {
                    final bank = _engine.chips[_engine.currentPlayer];
                    final effective = amt > bank ? bank : amt;
                    return ArcadeButton(
                      label: 'BET $effective',
                      icon: Icons.toll_rounded,
                      color: ArcadeColors.amber,
                      compact: true,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: () => _placeBet(effective),
                    );
                  }).toList(),
                ),
              ] else ...<Widget>[
                for (int p = 0; p < 2; p++) ...<Widget>[
                  _buildSeatHand(p),
                  if (p == 0) const SizedBox(height: 10),
                ],
                const SizedBox(height: 12),
                if (_engine.phase == _BjPhase.playing &&
                    !(_engine.vsBot && _engine.currentPlayer == 1))
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: <Widget>[
                      ArcadeButton(
                        label: 'HIT',
                        icon: Icons.add_card_rounded,
                        color: ArcadeColors.cyan,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _actHit,
                      ),
                      ArcadeButton(
                        label: 'STAND',
                        icon: Icons.pan_tool_rounded,
                        color: ArcadeColors.emerald,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _actStand,
                      ),
                      ArcadeButton(
                        label: 'DOUBLE 2×',
                        icon: Icons.bolt_rounded,
                        color: ArcadeColors.amber,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _engine.canDoubleDown(_engine.currentPlayer)
                            ? _actDouble
                            : null,
                      ),
                    ],
                  )
                else if (_engine.phase == _BjPhase.roundEnd)
                  ArcadeButton(
                    label: 'NEXT ROUND',
                    icon: Icons.play_arrow_rounded,
                    color: ArcadeColors.emerald,
                    hapticsEnabled: widget.cache.hapticsEnabled,
                    onPressed: () => setState(() => _engine.nextRound()),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeatHand(int p) {
    final eval = _BlackjackEngine.evaluateHand(_engine.hands[p]);
    final isTurn = _engine.phase == _BjPhase.playing && _engine.currentPlayer == p;
    final pColor = ArcadeColors.playerColor(p);
    final note = _engine.roundNotes[p];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isTurn ? pColor.withValues(alpha: 0.1) : ArcadeColors.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isTurn ? pColor : ArcadeColors.borderSubtle,
          width: isTurn ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '${_nameOf(p)} (Bet ${_engine.bets[p]})',
                style: TextStyle(
                  color: pColor,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              Text(
                note.isNotEmpty
                    ? note
                    : '${eval.total}${eval.isSoft ? " Soft" : ""}${eval.isBust ? " BUST" : ""}',
                style: TextStyle(
                  color: eval.isBust ? ArcadeColors.coral : ArcadeColors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            alignment: WrapAlignment.center,
            children: _engine.hands[p]
                .map((c) => PlayingCardView(card: c, width: 48, height: 68))
                .toList(),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 6. 5-CARD DRAW POKER (2–4P, Check/Bet/Raise/Fold, Swap <= 3, Showdown)
// ===========================================================================

enum _PokerStreet { bet1, draw, bet2, showdown, finished }

class _PokerDrawEngine {
  _PokerDrawEngine({
    required this.playerCount,
    required this.vsBot,
    math.Random? rng,
  }) : _rng = rng ?? math.Random() {
    reset(nextPlayerCount: playerCount, nextVsBot: vsBot);
  }

  final math.Random _rng;
  int playerCount;
  bool vsBot;
  static const int totalHands = 4;
  static const int startingChips = 300;
  static const int ante = 10;

  late List<PlayingCard> deck;
  late List<PlayingCard> discardPool;
  late List<int> chips;
  late List<int> streetCommitted;
  late List<bool> folded;
  late List<bool> actedThisStreet;
  late List<List<PlayingCard>> hands;

  int handNumber = 1;
  int pot = 0;
  int currentBet = 0;
  int raisesThisStreet = 0;
  int currentPlayer = 0;
  int moveCount = 0;
  _PokerStreet street = _PokerStreet.bet1;
  String statusMessage = '';
  String showdownSummary = '';
  int? winnerIndex;

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;
    chips = List<int>.filled(playerCount, startingChips);
    handNumber = 1;
    moveCount = 0;
    winnerIndex = null;
    startHand();
  }

  void startHand() {
    deck = DeckUtils.standardDeck(_rng, true);
    discardPool = <PlayingCard>[];
    folded = List<bool>.filled(playerCount, false);
    streetCommitted = List<int>.filled(playerCount, 0);
    actedThisStreet = List<bool>.filled(playerCount, false);
    hands = List<List<PlayingCard>>.generate(playerCount, (_) => <PlayingCard>[]);
    pot = 0;
    currentBet = 0;
    raisesThisStreet = 0;
    showdownSummary = '';

    for (int p = 0; p < playerCount; p++) {
      if (chips[p] < ante) chips[p] = ante; // Minimum table stake
      chips[p] -= ante;
      pot += ante;
      hands[p] = DeckUtils.sortByRank(
        <PlayingCard>[for (int k = 0; k < 5; k++) deck.removeAt(0)],
      );
    }

    currentPlayer = 0;
    street = _PokerStreet.bet1;
    statusMessage = 'Hand $handNumber/$totalHands · Pot: $pot';
  }

  List<int> activePlayers() => <int>[
        for (int p = 0; p < playerCount; p++)
          if (!folded[p]) p,
      ];

  int toCallFor(int p) => (currentBet - streetCommitted[p]).clamp(0, chips[p]);

  bool canRaise(int p) =>
      raisesThisStreet < 1 && chips[p] > toCallFor(p);

  int get betUnit => street == _PokerStreet.bet1 ? 20 : 30;

  void _advanceStreetOrTurn() {
    final active = activePlayers();
    if (active.length <= 1) {
      _awardUncontested(active.first);
      return;
    }

    final allSettled = active.every(
      (p) =>
          actedThisStreet[p] &&
          (streetCommitted[p] == currentBet || chips[p] == 0),
    );

    if (allSettled) {
      if (street == _PokerStreet.bet1) {
        street = _PokerStreet.draw;
        actedThisStreet = List<bool>.filled(playerCount, false);
        currentPlayer = active.first;
        statusMessage = 'Draw Phase: Swap up to 3 cards.';
      } else if (street == _PokerStreet.draw) {
        street = _PokerStreet.bet2;
        streetCommitted = List<int>.filled(playerCount, 0);
        actedThisStreet = List<bool>.filled(playerCount, false);
        currentBet = 0;
        raisesThisStreet = 0;
        currentPlayer = active.first;
        statusMessage = 'Final Betting Round · Pot: $pot';
      } else if (street == _PokerStreet.bet2) {
        _resolveShowdown();
      }
      return;
    }

    for (int step = 1; step <= playerCount; step++) {
      final cand = (currentPlayer + step) % playerCount;
      if (!folded[cand] &&
          (!actedThisStreet[cand] || streetCommitted[cand] < currentBet)) {
        currentPlayer = cand;
        return;
      }
    }
  }

  void fold() {
    folded[currentPlayer] = true;
    actedThisStreet[currentPlayer] = true;
    moveCount++;
    _advanceStreetOrTurn();
  }

  void checkOrCall() {
    final due = toCallFor(currentPlayer);
    chips[currentPlayer] -= due;
    streetCommitted[currentPlayer] += due;
    pot += due;
    actedThisStreet[currentPlayer] = true;
    moveCount++;
    _advanceStreetOrTurn();
  }

  void betOrRaise() {
    if (!canRaise(currentPlayer)) {
      checkOrCall();
      return;
    }
    final due = toCallFor(currentPlayer);
    final raiseAmt = betUnit.clamp(0, chips[currentPlayer] - due);
    final total = due + raiseAmt;
    chips[currentPlayer] -= total;
    streetCommitted[currentPlayer] += total;
    pot += total;
    if (streetCommitted[currentPlayer] > currentBet) {
      currentBet = streetCommitted[currentPlayer];
      raisesThisStreet++;
    }
    actedThisStreet[currentPlayer] = true;
    moveCount++;
    _advanceStreetOrTurn();
  }

  void swapCards(Set<int> indicesToSwap) {
    if (street != _PokerStreet.draw) return;
    final sortedIdx = indicesToSwap.toList()..sort((a, b) => b.compareTo(a));
    final count = sortedIdx.length.clamp(0, 3);
    for (int i = 0; i < count; i++) {
      final idx = sortedIdx[i];
      if (idx >= 0 && idx < hands[currentPlayer].length) {
        discardPool.add(hands[currentPlayer].removeAt(idx));
      }
    }
    for (int i = 0; i < count; i++) {
      if (deck.isEmpty && discardPool.isNotEmpty) {
        deck.addAll(discardPool);
        discardPool.clear();
        deck.shuffle(_rng);
      }
      if (deck.isNotEmpty) {
        hands[currentPlayer].add(deck.removeAt(0));
      }
    }
    hands[currentPlayer] = DeckUtils.sortByRank(hands[currentPlayer]);
    actedThisStreet[currentPlayer] = true;
    moveCount++;
    _advanceStreetOrTurn();
  }

  void _awardUncontested(int winner) {
    chips[winner] += pot;
    showdownSummary = 'All opponents folded! Player ${winner + 1} wins $pot chips.';
    _finishHandOrMatch();
  }

  void _resolveShowdown() {
    final active = activePlayers();
    int bestScore = -1;
    final winners = <int>[];
    final desc = <String>[];

    for (final p in active) {
      final eval = PokerHandEvaluator.evaluate(hands[p]);
      desc.add('P${p + 1}: ${eval.categoryName}');
      if (eval.score > bestScore) {
        bestScore = eval.score;
        winners
          ..clear()
          ..add(p);
      } else if (eval.score == bestScore) {
        winners.add(p);
      }
    }

    final share = pot ~/ winners.length;
    for (final w in winners) {
      chips[w] += share;
    }
    showdownSummary =
        '${desc.join(' · ')} -> ${winners.map((w) => "P${w + 1}").join(" & ")} won $pot!';
    _finishHandOrMatch();
  }

  void _finishHandOrMatch() {
    if (handNumber >= totalHands) {
      street = _PokerStreet.finished;
      int best = -1;
      int? win;
      bool tie = false;
      for (int p = 0; p < playerCount; p++) {
        if (chips[p] > best) {
          best = chips[p];
          win = p;
          tie = false;
        } else if (chips[p] == best) {
          tie = true;
        }
      }
      winnerIndex = tie ? null : win;
      statusMessage = showdownSummary;
    } else {
      street = _PokerStreet.showdown;
      statusMessage = showdownSummary;
    }
  }

  void nextHand() {
    if (street != _PokerStreet.showdown) return;
    handNumber++;
    startHand();
  }

  Set<int> chooseBotSwaps(BotDifficulty difficulty) {
    final hand = hands[currentPlayer];
    final eval = PokerHandEvaluator.evaluate(hand);

    if (difficulty == BotDifficulty.easy) {
      final counts = <int, int>{};
      for (final c in hand) {
        counts[c.rank] = (counts[c.rank] ?? 0) + 1;
      }
      final swap = <int>{};
      for (int i = 0; i < hand.length && swap.length < 3; i++) {
        if ((counts[hand[i].rank] ?? 0) == 1 && _rng.nextBool()) {
          swap.add(i);
        }
      }
      return swap;
    }

    // Keep made straight/flush/full house/trips/pairs
    if (eval.category.rankValue >= PokerHandCategory.straight.rankValue) {
      return <int>{};
    }

    final rankCounts = <int, int>{};
    final suitCounts = <CardSuit, int>{};
    for (final c in hand) {
      rankCounts[c.rank] = (rankCounts[c.rank] ?? 0) + 1;
      suitCounts[c.suit] = (suitCounts[c.suit] ?? 0) + 1;
    }

    // 4-to-a-flush draw
    for (final entry in suitCounts.entries) {
      if (entry.value == 4 && eval.category == PokerHandCategory.highCard) {
        for (int i = 0; i < hand.length; i++) {
          if (hand[i].suit != entry.key) return <int>{i};
        }
      }
    }

    // Keep pairs/trips, swap kickers up to 3 (keep Ace kicker on Super Hard with pair)
    final swaps = <int>{};
    for (int i = 0; i < hand.length; i++) {
      final cnt = rankCounts[hand[i].rank] ?? 0;
      if (cnt == 1) {
        if (difficulty == BotDifficulty.superHard &&
            _isAceCard(hand[i]) &&
            eval.category == PokerHandCategory.highCard) {
          continue;
        }
        swaps.add(i);
      }
    }
    while (swaps.length > 3) {
      swaps.remove(swaps.first);
    }
    return swaps;
  }

  String chooseBotBetAction(BotDifficulty difficulty) {
    final p = currentPlayer;
    final eval = PokerHandEvaluator.evaluate(hands[p]);
    final due = toCallFor(p);

    if (difficulty == BotDifficulty.easy) {
      if (due > 0 && eval.category == PokerHandCategory.highCard && _rng.nextDouble() < 0.25) {
        return 'fold';
      }
      if (eval.category.rankValue >= PokerHandCategory.twoPair.rankValue && canRaise(p)) {
        return 'raise';
      }
      return 'call';
    }

    if (difficulty == BotDifficulty.hard) {
      if (due > 0 && eval.category == PokerHandCategory.highCard) {
        return 'fold';
      }
      if (eval.category.rankValue >= PokerHandCategory.onePair.rankValue &&
          canRaise(p) &&
          due == 0) {
        return 'raise';
      }
      return 'call';
    }

    // Super Hard: pot odds + semi-bluff on strong hands
    if (eval.category.rankValue >= PokerHandCategory.twoPair.rankValue && canRaise(p)) {
      return 'raise';
    }
    if (eval.category == PokerHandCategory.onePair) {
      return due == 0 && canRaise(p) && _rng.nextDouble() < 0.45 ? 'raise' : 'call';
    }
    if (due > 0 && street == _PokerStreet.bet2) {
      return 'fold';
    }
    if (due == 0 && _rng.nextDouble() < 0.18 && canRaise(p)) {
      return 'raise'; // Selective bluff
    }
    return due <= 20 ? 'call' : 'fold';
  }
}

class PokerDrawScreen extends StatefulWidget {
  const PokerDrawScreen({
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
  State<PokerDrawScreen> createState() => _PokerDrawScreenState();
}

class _PokerDrawScreenState extends State<PokerDrawScreen> {
  late _PokerDrawEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  final Set<int> _selectedSwaps = <int>{};
  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.pokerDraw);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    final pCount = cfg?.playerCount ?? snap?.playerCount ?? (vsBot ? 2 : 2);
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.pokerDraw);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _PokerDrawEngine(playerCount: pCount, vsBot: vsBot);
    _sessionId = 'poker_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _selectedSwaps.clear();
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.street == _PokerStreet.finished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        playerCount: _engine.playerCount,
      );

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot &&
        _engine.street != _PokerStreet.showdown &&
        _engine.street != _PokerStreet.finished &&
        _engine.currentPlayer > 0) {
      _botTimer = Timer(const Duration(milliseconds: 600), () {
        if (!mounted || _engine.currentPlayer == 0) return;
        if (_engine.street == _PokerStreet.draw) {
          final swaps = _engine.chooseBotSwaps(_difficulty);
          _performSwap(swaps, fromBot: true);
        } else {
          final act = _engine.chooseBotBetAction(_difficulty);
          _performBet(act, fromBot: true);
        }
      });
    }
  }

  Future<void> _afterAction(int prevPlayer) async {
    if (_engine.street == _PokerStreet.finished) {
      setState(() => _showVictoryOverlay = true);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.pokerDraw,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.chips,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
      return;
    }

    if (!_engine.vsBot &&
        _engine.street != _PokerStreet.showdown &&
        _engine.currentPlayer != prevPlayer) {
      setState(() => _passCurtainVisible = true);
    }
    _maybeTriggerBot();
  }

  Future<void> _performBet(String action, {bool fromBot = false}) async {
    if (_passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    final prev = _engine.currentPlayer;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      action == 'fold' ? ArcadeSfx.error : ArcadeSfx.tap,
    );

    setState(() {
      _selectedSwaps.clear();
      if (action == 'fold') {
        _engine.fold();
      } else if (action == 'raise') {
        _engine.betOrRaise();
      } else {
        _engine.checkOrCall();
      }
    });
    await _afterAction(prev);
  }

  Future<void> _performSwap(Set<int> indices, {bool fromBot = false}) async {
    if (_passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    final prev = _engine.currentPlayer;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);

    setState(() {
      _engine.swapCards(indices);
      _selectedSwaps.clear();
    });
    await _afterAction(prev);
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextPlayerCount: nextPlayerCount, nextVsBot: nextVsBot);
      _sessionId = 'poker_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _selectedSwaps.clear();
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.pokerDraw);
    final active = _engine.currentPlayer;
    final isHumanTurn = !(_engine.vsBot && active > 0);
    final eval = PokerHandEvaluator.evaluate(_engine.hands[active]);
    final due = _engine.toCallFor(active);
    final isFinished = _engine.street == _PokerStreet.finished;

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: _engine.playerCount,
      scores: _engine.chips,
      scoreUnit: 'chips',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      eliminatedPlayers: <int>{
        for (int p = 0; p < _engine.playerCount; p++)
          if (_engine.folded[p]) p,
      },
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onChangePlayerCount: (count) => _handleRestart(nextPlayerCount: count),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: 'Hand ${_engine.handNumber}/${_PokerDrawEngine.totalHands} · Pot: ${_engine.pot}',
      isFinished: isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: List<String>.generate(
        _engine.playerCount,
        (i) => '${_nameOf(i)}: ${_engine.chips[i]}',
      ).join(' · '),
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: _nameOf(active),
                  playerColor: ArcadeColors.playerColor(active),
                  prompt: 'Your turn in Hand ${_engine.handNumber} (Pot: ${_engine.pot}).',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _InfoBanner(
                      text: _engine.street == _PokerStreet.showdown || isFinished
                          ? _engine.showdownSummary
                          : 'Pot: ${_engine.pot} · ${_engine.statusMessage}',
                      color: ArcadeColors.coral,
                      icon: Icons.casino_rounded,
                    ),
                    const SizedBox(height: 12),
                    if (_engine.street == _PokerStreet.showdown || isFinished) ...<Widget>[
                      for (int p = 0; p < _engine.playerCount; p++) ...<Widget>[
                        if (!_engine.folded[p]) _buildRevealSeat(p),
                        const SizedBox(height: 8),
                      ],
                      if (_engine.street == _PokerStreet.showdown)
                        ArcadeButton(
                          label: 'NEXT HAND',
                          icon: Icons.play_arrow_rounded,
                          color: ArcadeColors.emerald,
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onPressed: () {
                            setState(() => _engine.nextHand());
                            _maybeTriggerBot();
                          },
                        ),
                    ] else ...<Widget>[
                      Text(
                        isHumanTurn
                            ? '${_nameOf(active)} — ${eval.categoryName}'
                            : '${_nameOf(active)} is deciding...',
                        style: TextStyle(
                          color: ArcadeColors.playerColor(active),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List<Widget>.generate(5, (i) {
                          final card = _engine.hands[active][i];
                          final selected = _selectedSwaps.contains(i);
                          return PlayingCardView(
                            card: card.copyWith(faceUp: isHumanTurn),
                            width: 54,
                            height: 78,
                            selected: selected,
                            accentColor: ArcadeColors.amber,
                            onTap: isHumanTurn && _engine.street == _PokerStreet.draw
                                ? () {
                                    setState(() {
                                      if (selected) {
                                        _selectedSwaps.remove(i);
                                      } else if (_selectedSwaps.length < 3) {
                                        _selectedSwaps.add(i);
                                      }
                                    });
                                  }
                                : null,
                          );
                        }),
                      ),
                      const SizedBox(height: 12),
                      if (isHumanTurn) ...<Widget>[
                        if (_engine.street == _PokerStreet.draw)
                          ArcadeButton(
                            label: _selectedSwaps.isEmpty
                                ? 'STAND PAT (0 SWAP)'
                                : 'SWAP ${_selectedSwaps.length} CARD${_selectedSwaps.length > 1 ? "S" : ""}',
                            icon: Icons.swap_horiz_rounded,
                            color: ArcadeColors.cyan,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: () => _performSwap(_selectedSwaps),
                          )
                        else
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: <Widget>[
                              ArcadeButton(
                                label: 'FOLD',
                                icon: Icons.close_rounded,
                                color: ArcadeColors.coral,
                                outlined: true,
                                compact: true,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () => _performBet('fold'),
                              ),
                              ArcadeButton(
                                label: due == 0 ? 'CHECK' : 'CALL $due',
                                icon: Icons.check_rounded,
                                color: ArcadeColors.emerald,
                                compact: true,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () => _performBet('call'),
                              ),
                              if (_engine.canRaise(active))
                                ArcadeButton(
                                  label: due == 0
                                      ? 'BET ${_engine.betUnit}'
                                      : 'RAISE +${_engine.betUnit}',
                                  icon: Icons.trending_up_rounded,
                                  color: ArcadeColors.amber,
                                  compact: true,
                                  hapticsEnabled: widget.cache.hapticsEnabled,
                                  onPressed: () => _performBet('raise'),
                                ),
                            ],
                          ),
                      ],
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildRevealSeat(int p) {
    final eval = PokerHandEvaluator.evaluate(_engine.hands[p]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '${_nameOf(p)} · ${eval.categoryName}',
          style: TextStyle(
            color: ArcadeColors.playerColor(p),
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 5,
          children: _engine.hands[p]
              .map((c) => PlayingCardView(card: c, width: 44, height: 64))
              .toList(),
        ),
      ],
    );
  }
}

// ===========================================================================
// 7. HIGH-LOW STREAK (2–4P, Higher/Lower Multiplier Streak, Probability Bot)
// ===========================================================================

class _HighLowEngine {
  _HighLowEngine({
    required this.playerCount,
    required this.vsBot,
    math.Random? rng,
  }) : _rng = rng ?? math.Random() {
    reset(nextPlayerCount: playerCount, nextVsBot: vsBot);
  }

  final math.Random _rng;
  int playerCount;
  bool vsBot;
  static const int turnsPerPlayer = 5;

  late List<PlayingCard> deck;
  final List<PlayingCard> seenCards = <PlayingCard>[];
  late List<int> bankedScores;
  late PlayingCard currentCard;
  PlayingCard? lastFlippedCard;

  int round = 1;
  int currentPlayer = 0;
  int streak = 0;
  int unbanked = 0;
  int moveCount = 0;
  bool isFinished = false;
  int? winnerIndex;
  String statusMessage = 'Guess Higher or Lower, or Cash Out to bank your streak!';

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;
    _refillDeck();
    bankedScores = List<int>.filled(playerCount, 0);
    round = 1;
    currentPlayer = 0;
    streak = 0;
    unbanked = 0;
    moveCount = 0;
    isFinished = false;
    winnerIndex = null;
    lastFlippedCard = null;
    currentCard = _drawCard();
    statusMessage = 'Base card ${currentCard.label}: Higher or Lower?';
  }

  void _refillDeck() {
    deck = DeckUtils.standardDeck(_rng, true);
    seenCards.clear();
  }

  PlayingCard _drawCard() {
    if (deck.isEmpty) _refillDeck();
    final c = deck.removeAt(0);
    seenCards.add(c);
    return c;
  }

  void _advanceTurn() {
    streak = 0;
    unbanked = 0;
    if (currentPlayer + 1 < playerCount) {
      currentPlayer++;
    } else if (round < turnsPerPlayer) {
      currentPlayer = 0;
      round++;
    } else {
      isFinished = true;
      int best = -1;
      int? win;
      bool tie = false;
      for (int p = 0; p < playerCount; p++) {
        if (bankedScores[p] > best) {
          best = bankedScores[p];
          win = p;
          tie = false;
        } else if (bankedScores[p] == best) {
          tie = true;
        }
      }
      winnerIndex = tie ? null : win;
    }
    if (!isFinished) {
      currentCard = _drawCard();
    }
  }

  /// Returns: 'correct', 'push', or 'bust'
  String guess({required bool higher, required String Function(int) nameOf}) {
    if (isFinished) return 'bust';
    moveCount++;
    final next = _drawCard();
    lastFlippedCard = next;

    final curVal = _aceHighValue(currentCard);
    final nextVal = _aceHighValue(next);
    currentCard = next;

    if (nextVal == curVal) {
      unbanked += 5;
      statusMessage =
          '${next.label} matched rank! Safe Push (+5) -> Unbanked: $unbanked';
      return 'push';
    }

    final isCorrect = higher ? nextVal > curVal : nextVal < curVal;
    if (isCorrect) {
      streak++;
      final gain = 10 * streak;
      unbanked += gain;
      statusMessage =
          '${next.label} — Correct! Streak $streak× (+$gain) -> Unbanked: $unbanked';
      return 'correct';
    }

    statusMessage =
        '${next.label} — BUST! ${nameOf(currentPlayer)} lost unbanked streak.';
    _advanceTurn();
    return 'bust';
  }

  void cashOut(String Function(int) nameOf) {
    if (isFinished || unbanked <= 0) return;
    moveCount++;
    final banked = unbanked;
    bankedScores[currentPlayer] += banked;
    statusMessage = '${nameOf(currentPlayer)} cashed out +$banked pts!';
    _advanceTurn();
  }

  /// Returns 'cashout', 'higher', or 'lower'
  String chooseBotDecision(BotDifficulty difficulty) {
    final curVal = _aceHighValue(currentCard);

    if (difficulty == BotDifficulty.easy) {
      if (unbanked > 0 && streak >= 2 && _rng.nextDouble() < 0.6) {
        return 'cashout';
      }
      if (curVal <= 7) return 'higher';
      return 'lower';
    }

    int higherCount = 0;
    int lowerCount = 0;
    for (final c in deck) {
      final v = _aceHighValue(c);
      if (v > curVal) {
        higherCount++;
      } else if (v < curVal) {
        lowerCount++;
      }
    }
    final total = deck.isEmpty ? 1 : deck.length;
    final pHigher = higherCount / total;
    final pLower = lowerCount / total;
    final bestProb = math.max(pHigher, pLower);
    final bestDir = pHigher >= pLower ? 'higher' : 'lower';

    if (difficulty == BotDifficulty.hard) {
      if (unbanked > 0 && (bestProb < 0.62 || streak >= 3)) {
        return 'cashout';
      }
      return bestDir;
    }

    // Super Hard: exact EV + late-round deficit awareness
    if (unbanked > 0) {
      final nextGain = 10 * (streak + 1);
      final pTie = (total - higherCount - lowerCount) / total;
      final pWin = bestProb + pTie;
      final pLose = 1.0 - pWin;
      final evDelta = pWin * nextGain - pLose * unbanked;
      final maxOther = <int>[
        for (int p = 0; p < playerCount; p++)
          if (p != currentPlayer) bankedScores[p],
      ].fold<int>(0, math.max);

      final behindLate = round >= 4 && (bankedScores[currentPlayer] + unbanked) < maxOther;
      if (!behindLate && evDelta <= 2.0) {
        return 'cashout';
      }
      if (evDelta <= -10.0) {
        return 'cashout';
      }
    }
    return bestDir;
  }
}

class HighLowScreen extends StatefulWidget {
  const HighLowScreen({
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
  State<HighLowScreen> createState() => _HighLowScreenState();
}

class _HighLowScreenState extends State<HighLowScreen> {
  late _HighLowEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.highLow);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    final pCount = cfg?.playerCount ?? snap?.playerCount ?? (vsBot ? 2 : 2);
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.highLow);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _HighLowEngine(playerCount: pCount, vsBot: vsBot);
    _sessionId = 'hilow_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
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

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        playerCount: _engine.playerCount,
      );

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot && !_engine.isFinished && _engine.currentPlayer > 0) {
      _botTimer = Timer(const Duration(milliseconds: 680), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer == 0) return;
        final act = _engine.chooseBotDecision(_difficulty);
        if (act == 'cashout') {
          _cashOut(fromBot: true);
        } else {
          _guess(act == 'higher', fromBot: true);
        }
      });
    }
  }

  Future<void> _afterTurnAction() async {
    if (_engine.isFinished) {
      setState(() => _showVictoryOverlay = true);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.highLow,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.bankedScores,
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  Future<void> _guess(bool higher, {bool fromBot = false}) async {
    if (_engine.isFinished) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    final res = _engine.guess(higher: higher, nameOf: _nameOf);
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(
      res == 'bust' ? ArcadeSfx.error : ArcadeSfx.score,
    );
    setState(() {});
    await _afterTurnAction();
  }

  Future<void> _cashOut({bool fromBot = false}) async {
    if (_engine.isFinished || _engine.unbanked <= 0) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    _engine.cashOut(_nameOf);
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.win);
    setState(() {});
    await _afterTurnAction();
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextPlayerCount: nextPlayerCount, nextVsBot: nextVsBot);
      _sessionId = 'hilow_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.highLow);
    final active = _engine.currentPlayer;
    final isHumanTurn = !(_engine.vsBot && active > 0);

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: _engine.playerCount,
      scores: _engine.bankedScores,
      scoreUnit: 'pts',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onChangePlayerCount: (count) => _handleRestart(nextPlayerCount: count),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner:
          'Turn ${_engine.round}/${_HighLowEngine.turnsPerPlayer} · ${_engine.statusMessage}',
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: List<String>.generate(
        _engine.playerCount,
        (i) => '${_nameOf(i)}: ${_engine.bankedScores[i]} pts',
      ).join(' · '),
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _InfoBanner(
                text: _engine.statusMessage,
                color: ArcadeColors.cyan,
                icon: Icons.trending_up_rounded,
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _PileStackWidget(
                    label: 'Shoe',
                    count: _engine.deck.length,
                    accentColor: ArcadeColors.violet,
                    topCard: _engine.deck.isNotEmpty
                        ? _engine.deck.first.copyWith(faceUp: false)
                        : null,
                  ),
                  const SizedBox(width: 24),
                  Column(
                    children: <Widget>[
                      const Text(
                        'CURRENT CARD',
                        style: TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      PlayingCardView(
                        card: _engine.currentCard,
                        width: 78,
                        height: 112,
                        highlighted: true,
                        accentColor: ArcadeColors.playerColor(active),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _engine.unbanked > 0
                        ? ArcadeColors.amber
                        : ArcadeColors.borderSubtle,
                  ),
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    Text(
                      'Streak: ${_engine.streak}×',
                      style: const TextStyle(
                        color: ArcadeColors.cyan,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      'Unbanked: +${_engine.unbanked}',
                      style: const TextStyle(
                        color: ArcadeColors.amber,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (isHumanTurn && !_engine.isFinished)
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    ArcadeButton(
                      label: 'LOWER',
                      icon: Icons.arrow_downward_rounded,
                      color: ArcadeColors.coral,
                      compact: true,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: () => _guess(false),
                    ),
                    ArcadeButton(
                      label: 'HIGHER',
                      icon: Icons.arrow_upward_rounded,
                      color: ArcadeColors.emerald,
                      compact: true,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: () => _guess(true),
                    ),
                    ArcadeButton(
                      label: 'CASH OUT',
                      icon: Icons.savings_rounded,
                      color: ArcadeColors.amber,
                      compact: true,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: _engine.unbanked > 0 ? _cashOut : null,
                    ),
                  ],
                )
              else if (!_engine.isFinished)
                Text(
                  '${_nameOf(active)} is calculating odds...',
                  style: TextStyle(
                    color: ArcadeColors.playerColor(active),
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 8. THIRTY-ONE / BLITZ (2–4P, Maximize Single Suit to 31, Knock Showdown)
// ===========================================================================

enum _ThirtyOnePhase { draw, discard, finished }

class _ThirtyOneEngine {
  _ThirtyOneEngine({
    required this.playerCount,
    required this.vsBot,
    math.Random? rng,
  }) : _rng = rng ?? math.Random() {
    reset(nextPlayerCount: playerCount, nextVsBot: vsBot);
  }

  final math.Random _rng;
  int playerCount;
  bool vsBot;

  late List<PlayingCard> stock;
  late List<PlayingCard> discardPile;
  late List<List<PlayingCard>> hands;

  int currentPlayer = 0;
  int moveCount = 0;
  int? knockedBy;
  int finalTurnsLeft = 0;
  _ThirtyOnePhase phase = _ThirtyOnePhase.draw;
  int? winnerIndex;
  String statusMessage = 'Draw Stock/Discard, or Knock to call final round!';

  void reset({int? nextPlayerCount, bool? nextVsBot}) {
    if (nextPlayerCount != null) playerCount = nextPlayerCount.clamp(2, 4);
    if (nextVsBot != null) vsBot = nextVsBot;

    final deck = DeckUtils.standardDeck(_rng, true);
    hands = List<List<PlayingCard>>.generate(
      playerCount,
      (p) => deck.sublist(p * 3, p * 3 + 3),
    );
    discardPile = <PlayingCard>[deck[playerCount * 3]];
    stock = deck.sublist(playerCount * 3 + 1);
    currentPlayer = 0;
    moveCount = 0;
    knockedBy = null;
    finalTurnsLeft = 0;
    phase = _ThirtyOnePhase.draw;
    winnerIndex = null;
    statusMessage = 'Draw Stock or Discard (goal: 31 in one suit)!';

    for (int p = 0; p < playerCount; p++) {
      if (bestSuitScore(hands[p]).score == 31) {
        _finishBlitz(p);
        break;
      }
    }
  }

  static ({int score, CardSuit? suit, bool isTrips}) bestSuitScore(
    List<PlayingCard> cards,
  ) {
    final suitTotals = <CardSuit, int>{};
    for (final c in cards) {
      suitTotals[c.suit] = (suitTotals[c.suit] ?? 0) + _thirtyOneCardPoints(c);
    }
    CardSuit? bestSuit;
    int best = 0;
    for (final entry in suitTotals.entries) {
      if (entry.value > best) {
        best = entry.value;
        bestSuit = entry.key;
      }
    }
    final isTrips = cards.length == 3 &&
        cards[0].rank == cards[1].rank &&
        cards[1].rank == cards[2].rank;
    if (isTrips && best < 30) {
      return (score: 30, suit: null, isTrips: true);
    }
    return (score: best, suit: bestSuit, isTrips: false);
  }

  List<int> hudScores() {
    if (phase == _ThirtyOnePhase.finished) {
      return hands.map((h) => bestSuitScore(h).score).toList();
    }
    // Keep opponent scores hidden during active play
    return List<int>.filled(playerCount, 0);
  }

  bool get canKnock => knockedBy == null && phase == _ThirtyOnePhase.draw;

  void drawFromStock() {
    if (phase != _ThirtyOnePhase.draw) return;
    if (stock.isEmpty && discardPile.length > 1) {
      final top = discardPile.removeLast();
      stock.addAll(discardPile);
      discardPile.clear();
      discardPile.add(top);
      stock.shuffle(_rng);
    }
    if (stock.isEmpty) {
      _resolveShowdown();
      return;
    }
    hands[currentPlayer].add(stock.removeAt(0));
    phase = _ThirtyOnePhase.discard;
    moveCount++;
    statusMessage = 'Player ${currentPlayer + 1}: Discard 1 card.';
  }

  void drawFromDiscard() {
    if (phase != _ThirtyOnePhase.draw || discardPile.isEmpty) return;
    hands[currentPlayer].add(discardPile.removeLast());
    phase = _ThirtyOnePhase.discard;
    moveCount++;
    statusMessage = 'Player ${currentPlayer + 1}: Discard 1 card.';
  }

  void knock(String Function(int) nameOf) {
    if (!canKnock) return;
    knockedBy = currentPlayer;
    finalTurnsLeft = playerCount - 1;
    moveCount++;
    statusMessage =
        '${nameOf(currentPlayer)} KNOCKED! Every other player gets 1 final turn.';
    currentPlayer = (currentPlayer + 1) % playerCount;
    phase = _ThirtyOnePhase.draw;
  }

  void discardCard(int index, String Function(int) nameOf) {
    if (phase != _ThirtyOnePhase.discard) return;
    if (index < 0 || index >= hands[currentPlayer].length) return;
    final dropped = hands[currentPlayer].removeAt(index);
    discardPile.add(dropped);
    moveCount++;

    final eval = bestSuitScore(hands[currentPlayer]);
    if (eval.score == 31) {
      _finishBlitz(currentPlayer);
      return;
    }

    if (knockedBy != null) {
      finalTurnsLeft--;
      if (finalTurnsLeft <= 0) {
        _resolveShowdown();
        return;
      }
    }

    currentPlayer = (currentPlayer + 1) % playerCount;
    phase = _ThirtyOnePhase.draw;
    statusMessage =
        '${nameOf(currentPlayer)}: Draw Stock/Discard${canKnock ? " or Knock" : " (Final Turn!)"}.';
  }

  void _finishBlitz(int player) {
    phase = _ThirtyOnePhase.finished;
    winnerIndex = player;
    statusMessage = 'BLITZ 31! Player ${player + 1} hits 31 in one suit!';
  }

  void _resolveShowdown() {
    phase = _ThirtyOnePhase.finished;
    int best = -1;
    int? win;
    bool tie = false;
    for (int p = 0; p < playerCount; p++) {
      final s = bestSuitScore(hands[p]).score;
      if (s > best) {
        best = s;
        win = p;
        tie = false;
      } else if (s == best) {
        tie = true;
      }
    }
    winnerIndex = tie ? null : win;
    statusMessage = win == null
        ? 'Showdown Tie at $best!'
        : 'Showdown! Player ${win + 1} wins with $best!';
  }

  /// Returns 'knock', 'discard_pile', or 'stock'
  String chooseBotDraw(BotDifficulty difficulty) {
    final hand = hands[currentPlayer];
    final curScore = bestSuitScore(hand).score;

    if (canKnock) {
      if (difficulty == BotDifficulty.easy && curScore >= 22 && _rng.nextBool()) {
        return 'knock';
      }
      if (difficulty == BotDifficulty.hard && curScore >= 26) {
        return 'knock';
      }
      if (difficulty == BotDifficulty.superHard &&
          (curScore >= 27 || (curScore >= 24 && moveCount >= playerCount * 2))) {
        return 'knock';
      }
    }

    if (difficulty == BotDifficulty.easy || discardPile.isEmpty) {
      return 'stock';
    }

    final top = discardPile.last;
    final withTop = <PlayingCard>[...hand, top];
    int bestWithTop = curScore;
    for (int i = 0; i < withTop.length; i++) {
      final sub = <PlayingCard>[
        for (int j = 0; j < withTop.length; j++)
          if (j != i) withTop[j],
      ];
      final s = bestSuitScore(sub).score;
      if (s > bestWithTop) bestWithTop = s;
    }

    if (difficulty == BotDifficulty.hard) {
      return bestWithTop > curScore ? 'discard_pile' : 'stock';
    }
    // Super Hard: take from discard if it increases score by >= 2 or completes 28+
    return (bestWithTop >= curScore + 2 || bestWithTop >= 28)
        ? 'discard_pile'
        : 'stock';
  }

  int chooseBotDiscard(BotDifficulty difficulty) {
    final hand = hands[currentPlayer];
    int bestIdx = 0;
    double bestVal = -1;
    for (int i = 0; i < hand.length; i++) {
      final sub = <PlayingCard>[
        for (int j = 0; j < hand.length; j++)
          if (j != i) hand[j],
      ];
      final eval = bestSuitScore(sub);
      double val = eval.score.toDouble();
      if (difficulty == BotDifficulty.superHard) {
        // Tie-break on highest card inside best suit + ace retention
        for (final c in sub) {
          if (_isAceCard(c)) val += 0.4;
        }
      }
      if (val > bestVal) {
        bestVal = val;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}

class ThirtyOneScreen extends StatefulWidget {
  const ThirtyOneScreen({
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
  State<ThirtyOneScreen> createState() => _ThirtyOneScreenState();
}

class _ThirtyOneScreenState extends State<ThirtyOneScreen> {
  late _ThirtyOneEngine _engine;
  late String _sessionId;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;
  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;

  bool _passCurtainVisible = false;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.thirtyOne);
  }

  void _initMatch() {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    final vsBot = cfg?.vsBot ?? snap?.vsBot ?? true;
    final pCount = cfg?.playerCount ?? snap?.playerCount ?? (vsBot ? 3 : 2);
    _difficulty = cfg?.difficulty ?? widget.cache.difficultyFor(GameId.thirtyOne);
    _nextDifficulty = _difficulty;
    _playerNames = cfg?.playerNames ?? widget.cache.playerNames;
    _engine = _ThirtyOneEngine(playerCount: pCount, vsBot: vsBot);
    _sessionId = '31_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _passCurtainVisible = false;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.phase == _ThirtyOnePhase.finished) return;
      _elapsedSeconds++;
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  String _nameOf(int p) => _playerDisplayName(
        p,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        playerCount: _engine.playerCount,
      );

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_engine.vsBot &&
        _engine.phase != _ThirtyOnePhase.finished &&
        _engine.currentPlayer > 0) {
      _botTimer = Timer(const Duration(milliseconds: 620), () {
        if (!mounted || _engine.currentPlayer == 0) return;
        if (_engine.phase == _ThirtyOnePhase.draw) {
          final choice = _engine.chooseBotDraw(_difficulty);
          if (choice == 'knock') {
            _knock(fromBot: true);
          } else if (choice == 'discard_pile') {
            _drawDiscard(fromBot: true);
          } else {
            _drawStock(fromBot: true);
          }
        } else if (_engine.phase == _ThirtyOnePhase.discard) {
          final idx = _engine.chooseBotDiscard(_difficulty);
          _discard(idx, fromBot: true);
        }
      });
    }
  }

  void _drawStock({bool fromBot = false}) {
    if (_engine.phase != _ThirtyOnePhase.draw || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() => _engine.drawFromStock());
    _checkFinishedOrNext();
  }

  void _drawDiscard({bool fromBot = false}) {
    if (_engine.phase != _ThirtyOnePhase.draw || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() => _engine.drawFromDiscard());
    _maybeTriggerBot();
  }

  void _knock({bool fromBot = false}) {
    if (!_engine.canKnock || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    final prev = _engine.currentPlayer;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _engine.knock(_nameOf);
      if (!_engine.vsBot && _engine.currentPlayer != prev) {
        _passCurtainVisible = true;
      }
    });
    _maybeTriggerBot();
  }

  Future<void> _discard(int index, {bool fromBot = false}) async {
    if (_engine.phase != _ThirtyOnePhase.discard || _passCurtainVisible) return;
    if (_engine.vsBot && _engine.currentPlayer > 0 && !fromBot) return;
    final prev = _engine.currentPlayer;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      _engine.discardCard(index, _nameOf);
      if (!_engine.vsBot &&
          _engine.phase != _ThirtyOnePhase.finished &&
          _engine.currentPlayer != prev) {
        _passCurtainVisible = true;
      }
    });
    await _checkFinishedOrNext();
  }

  Future<void> _checkFinishedOrNext() async {
    if (_engine.phase == _ThirtyOnePhase.finished) {
      setState(() => _showVictoryOverlay = true);
      ArcadeAudioService.instance.playSfx(
        _engine.vsBot && _engine.winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
      final isNewHigh = await widget.cache.recordResult(
        gameId: GameId.thirtyOne,
        sessionId: _sessionId,
        playerCount: _engine.playerCount,
        vsBot: _engine.vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.hudScores(),
        winnerIndex: _engine.winnerIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() => _isNewHighScore = isNewHigh);
    } else {
      _maybeTriggerBot();
    }
  }

  void _handleRestart({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    setState(() {
      _difficulty = _nextDifficulty;
      _engine.reset(nextPlayerCount: nextPlayerCount, nextVsBot: nextVsBot);
      _sessionId = '31_${DateTime.now().millisecondsSinceEpoch}';
      _elapsedSeconds = 0;
      _passCurtainVisible = false;
      _showVictoryOverlay = false;
      _isNewHighScore = false;
    });
    _maybeTriggerBot();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.thirtyOne);
    final active = _engine.currentPlayer;
    final isHumanTurn = !(_engine.vsBot && active > 0);
    final isFinished = _engine.phase == _ThirtyOnePhase.finished;
    final eval = _ThirtyOneEngine.bestSuitScore(_engine.hands[active]);

    return GameShell(
      meta: meta,
      activePlayer: active,
      playerCount: _engine.playerCount,
      scores: _engine.hudScores(),
      scoreUnit: isFinished ? 'pts' : '',
      vsBot: _engine.vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      cache: widget.cache,
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => _handleRestart(),
      onChangeMode: widget.onChangeMode,
      onToggleBot: () => _handleRestart(nextVsBot: !_engine.vsBot),
      onChangePlayerCount: (count) => _handleRestart(nextPlayerCount: count),
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      moveCount: _engine.moveCount,
      elapsedSeconds: _elapsedSeconds,
      statusBanner: _engine.statusMessage,
      isFinished: isFinished,
      winnerIndex: _engine.winnerIndex,
      victorySummary: List<String>.generate(
        _engine.playerCount,
        (i) =>
            '${_nameOf(i)}: ${_ThirtyOneEngine.bestSuitScore(_engine.hands[i]).score}',
      ).join(' · '),
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: _CardTableFelt(
        accentColor: meta.accentColor,
        child: SingleChildScrollView(
          child: _passCurtainVisible
              ? PassDeviceCurtain(
                  playerName: _nameOf(active),
                  playerColor: ArcadeColors.playerColor(active),
                  prompt: _engine.knockedBy != null
                      ? '${_nameOf(_engine.knockedBy!)} knocked! Take your final turn.'
                      : 'Your turn! Draw Stock/Discard or Knock.',
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onReveal: () => setState(() => _passCurtainVisible = false),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _InfoBanner(
                      text: _engine.statusMessage,
                      color: _engine.knockedBy != null
                          ? ArcadeColors.amber
                          : ArcadeColors.emerald,
                      icon: _engine.knockedBy != null
                          ? Icons.gavel_rounded
                          : Icons.style_rounded,
                    ),
                    const SizedBox(height: 14),
                    if (isFinished) ...<Widget>[
                      for (int p = 0; p < _engine.playerCount; p++) ...<Widget>[
                        _buildRevealRow(p),
                        const SizedBox(height: 8),
                      ],
                    ] else ...<Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _PileStackWidget(
                            label: 'Stock',
                            count: _engine.stock.length,
                            accentColor: ArcadeColors.cyan,
                            highlighted:
                                isHumanTurn && _engine.phase == _ThirtyOnePhase.draw,
                            topCard: _engine.stock.isNotEmpty
                                ? _engine.stock.first.copyWith(faceUp: false)
                                : null,
                            onTap: isHumanTurn && _engine.phase == _ThirtyOnePhase.draw
                                ? _drawStock
                                : null,
                          ),
                          const SizedBox(width: 24),
                          _PileStackWidget(
                            label: 'Discard',
                            count: _engine.discardPile.length,
                            accentColor: ArcadeColors.amber,
                            highlighted:
                                isHumanTurn && _engine.phase == _ThirtyOnePhase.draw,
                            topCard: _engine.discardPile.isNotEmpty
                                ? _engine.discardPile.last
                                : null,
                            onTap: isHumanTurn && _engine.phase == _ThirtyOnePhase.draw
                                ? _drawDiscard
                                : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '${_nameOf(active)} Hand',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ArcadeColors.playerColor(active),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          if (isHumanTurn) ...<Widget>[
                            const SizedBox(width: 8),
                            Text(
                              'Best Suit: ${eval.score}${eval.suit != null ? " (${eval.suit!.symbol})" : ""}',
                              style: const TextStyle(
                                color: ArcadeColors.emerald,
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List<Widget>.generate(
                          _engine.hands[active].length,
                          (i) {
                            final c = _engine.hands[active][i];
                            return PlayingCardView(
                              card: c.copyWith(faceUp: isHumanTurn),
                              width: 56,
                              height: 80,
                              highlighted:
                                  isHumanTurn && eval.suit != null && c.suit == eval.suit,
                              accentColor: ArcadeColors.emerald,
                              onTap: isHumanTurn && _engine.phase == _ThirtyOnePhase.discard
                                  ? () => _discard(i)
                                  : null,
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (isHumanTurn && _engine.canKnock)
                        ArcadeButton(
                          label: 'KNOCK (CALL SHOWDOWN)',
                          icon: Icons.gavel_rounded,
                          color: ArcadeColors.amber,
                          compact: true,
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onPressed: _knock,
                        ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildRevealRow(int p) {
    final eval = _ThirtyOneEngine.bestSuitScore(_engine.hands[p]);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            '${_nameOf(p)} (${eval.score})',
            style: TextStyle(
              color: ArcadeColors.playerColor(p),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
        Wrap(
          spacing: 4,
          children: _engine.hands[p]
              .map((c) => PlayingCardView(card: c, width: 42, height: 60))
              .toList(),
        ),
      ],
    );
  }
}
