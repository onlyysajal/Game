import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/arcade_theme.dart';

/// Four classic playing-card suits styled for the Neon Tactile Arcade palette.
enum CardSuit {
  spades('spades', 'Spades', '♠', false, ArcadeColors.cyan),
  hearts('hearts', 'Hearts', '♥', true, ArcadeColors.coral),
  diamonds('diamonds', 'Diamonds', '♦', true, ArcadeColors.amber),
  clubs('clubs', 'Clubs', '♣', false, Color(0xFFE2F6FF));

  const CardSuit(
    this.storageKey,
    this.label,
    this.symbol,
    this.isRed,
    this.color,
  );

  final String storageKey;
  final String label;
  final String symbol;
  final bool isRed;
  final Color color;

  static CardSuit fromStorageKey(String? key) {
    for (final suit in CardSuit.values) {
      if (suit.storageKey == key) return suit;
    }
    return CardSuit.spades;
  }
}

/// Immutable playing card model with rank 1..13 (Ace..King) and JSON support.
class PlayingCard {
  const PlayingCard({
    required this.suit,
    required this.rank,
    this.faceUp = true,
  }) : assert(rank >= 1 && rank <= 13);

  final CardSuit suit;
  final int rank;
  final bool faceUp;

  String get id => '${suit.storageKey}_$rank';

  String get rankLabel => DeckUtils.rankLabel(rank);

  String get label => '$rankLabel${suit.symbol}';

  bool get isRed => suit.isRed;

  /// Rank value where Ace = 14 (useful for trick-taking and poker).
  int get aceHighRank => rank == 1 ? 14 : rank;

  PlayingCard copyWith({
    CardSuit? suit,
    int? rank,
    bool? faceUp,
  }) {
    return PlayingCard(
      suit: suit ?? this.suit,
      rank: rank ?? this.rank,
      faceUp: faceUp ?? this.faceUp,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'suit': suit.storageKey,
        'rank': rank,
        'faceUp': faceUp,
      };

  static PlayingCard fromJson(Map<String, dynamic> json) {
    return PlayingCard(
      suit: CardSuit.fromStorageKey(json['suit'] as String?),
      rank: ((json['rank'] as num?) ?? 1).toInt().clamp(1, 13),
      faceUp: (json['faceUp'] as bool?) ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayingCard && other.suit == suit && other.rank == rank;
  }

  @override
  int get hashCode => Object.hash(suit, rank);

  @override
  String toString() => label;
}

/// Deck generation and sorting utilities.
abstract final class DeckUtils {
  static List<PlayingCard> standardDeck([
    math.Random? random,
    bool faceUp = false,
  ]) {
    final rng = random ?? math.Random();
    final deck = <PlayingCard>[
      for (final suit in CardSuit.values)
        for (int rank = 1; rank <= 13; rank++)
          PlayingCard(suit: suit, rank: rank, faceUp: faceUp),
    ];
    deck.shuffle(rng);
    return deck;
  }

  static String rankLabel(int rank) {
    switch (rank) {
      case 1:
        return 'A';
      case 11:
        return 'J';
      case 12:
        return 'Q';
      case 13:
        return 'K';
      default:
        return '$rank';
    }
  }

  static List<PlayingCard> sortBySuitAndRank(
    Iterable<PlayingCard> cards, {
    bool aceHigh = true,
  }) {
    final list = cards.toList();
    list.sort((a, b) {
      final suitCmp = a.suit.index.compareTo(b.suit.index);
      if (suitCmp != 0) return suitCmp;
      final ar = aceHigh ? a.aceHighRank : a.rank;
      final br = aceHigh ? b.aceHighRank : b.rank;
      return ar.compareTo(br);
    });
    return list;
  }

  static List<PlayingCard> sortByRank(
    Iterable<PlayingCard> cards, {
    bool aceHigh = true,
    bool twoHigh = false,
  }) {
    final list = cards.toList();
    int rankOrder(PlayingCard c) {
      if (twoHigh) {
        if (c.rank == 2) return 15;
        if (c.rank == 1) return 14;
        return c.rank;
      }
      return aceHigh ? c.aceHighRank : c.rank;
    }

    list.sort((a, b) {
      final cmp = rankOrder(a).compareTo(rankOrder(b));
      if (cmp != 0) return cmp;
      return a.suit.index.compareTo(b.suit.index);
    });
    return list;
  }
}

/// Animated 3D/tactile neon vector playing card widget.
class PlayingCardView extends StatelessWidget {
  const PlayingCardView({
    super.key,
    required this.card,
    this.width = 56,
    this.height = 80,
    this.selected = false,
    this.highlighted = false,
    this.dimmed = false,
    this.compact = false,
    this.accentColor,
    this.onTap,
    this.onDoubleTap,
  });

  final PlayingCard card;
  final double width;
  final double height;
  final bool selected;
  final bool highlighted;
  final bool dimmed;
  final bool compact;
  final Color? accentColor;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final glowColor = accentColor ??
        (selected
            ? ArcadeColors.amber
            : highlighted
                ? ArcadeColors.emerald
                : card.suit.color);

    final Widget content = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: card.faceUp ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, flipValue, _) {
        final showFront = flipValue >= 0.5;
        final angle = (1.0 - flipValue) * math.pi;
        final displayAngle = showFront ? angle : (math.pi - angle);

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0014)
            ..rotateY(displayAngle),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: width,
            height: height,
            transform: Matrix4.translationValues(0, selected ? -6.0 : 0.0, 0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(width < 46 ? 7 : 10),
              color: showFront
                  ? const Color(0xFF131B2E)
                  : const Color(0xFF0E1526),
              gradient: showFront
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        const Color(0xFF1A243D),
                        const Color(0xFF0E1424),
                      ],
                    )
                  : const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Color(0xFF16223C),
                        Color(0xFF0B101D),
                      ],
                    ),
              border: Border.all(
                color: selected
                    ? ArcadeColors.amber
                    : highlighted
                        ? ArcadeColors.emerald
                        : showFront
                            ? card.suit.color.withValues(alpha: 0.55)
                            : ArcadeColors.cyan.withValues(alpha: 0.35),
                width: selected || highlighted ? 1.9 : 1.15,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: (selected || highlighted)
                      ? glowColor.withValues(alpha: 0.38)
                      : Colors.black.withValues(alpha: 0.45),
                  blurRadius: selected || highlighted ? 12 : 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(width < 46 ? 6 : 9),
              child: Opacity(
                opacity: dimmed ? 0.46 : 1.0,
                child: showFront ? _buildFront() : _buildBack(),
              ),
            ),
          ),
        );
      },
    );

    if (onTap == null && onDoubleTap == null) {
      return content;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: content,
    );
  }

  Widget _buildFront() {
    final suitColor = card.suit.color;
    final verySmall = width < 44;
    final isCompact = compact || width < 52;
    final cornerFontSize = verySmall
        ? 9.5
        : isCompact
            ? 11.0
            : 13.0;
    final centerFontSize = verySmall
        ? 15.0
        : isCompact
            ? 19.0
            : (height * 0.32).clamp(18.0, 28.0);
    final pad = verySmall ? 2.5 : 4.5;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.9,
                colors: <Color>[
                  suitColor.withValues(alpha: 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          top: pad,
          left: pad,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                card.rankLabel,
                style: TextStyle(
                  color: suitColor,
                  fontSize: cornerFontSize,
                  fontWeight: FontWeight.w900,
                  height: 0.95,
                ),
              ),
              Text(
                card.suit.symbol,
                style: TextStyle(
                  color: suitColor,
                  fontSize: cornerFontSize - 1,
                  height: 0.95,
                ),
              ),
            ],
          ),
        ),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: card.rank >= 11 || card.rank == 1
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        card.suit.symbol,
                        style: TextStyle(
                          color: suitColor,
                          fontSize: centerFontSize,
                          height: 1.0,
                          shadows: <Shadow>[
                            Shadow(
                              color: suitColor.withValues(alpha: 0.55),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                      if (!verySmall && height >= 64)
                        Text(
                          card.rankLabel,
                          style: TextStyle(
                            color: suitColor.withValues(alpha: 0.85),
                            fontSize: cornerFontSize - 1,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                    ],
                  )
                : Text(
                    card.suit.symbol,
                    style: TextStyle(
                      color: suitColor,
                      fontSize: centerFontSize,
                      height: 1.0,
                      shadows: <Shadow>[
                        Shadow(
                          color: suitColor.withValues(alpha: 0.45),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        if (!verySmall && height >= 64)
          Positioned(
            bottom: pad,
            right: pad,
            child: Transform.rotate(
              angle: math.pi,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    card.rankLabel,
                    style: TextStyle(
                      color: suitColor.withValues(alpha: 0.85),
                      fontSize: cornerFontSize - 1,
                      fontWeight: FontWeight.w900,
                      height: 0.95,
                    ),
                  ),
                  Text(
                    card.suit.symbol,
                    style: TextStyle(
                      color: suitColor.withValues(alpha: 0.85),
                      fontSize: cornerFontSize - 2,
                      height: 0.95,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBack() {
    return CustomPaint(
      painter: _NeonCardBackPainter(),
      child: Center(
        child: Container(
          width: (width * 0.42).clamp(14.0, 26.0),
          height: (width * 0.42).clamp(14.0, 26.0),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ArcadeColors.cyan.withValues(alpha: 0.14),
            border: Border.all(
              color: ArcadeColors.cyan.withValues(alpha: 0.6),
              width: 1.1,
            ),
          ),
          child: Icon(
            Icons.auto_awesome_rounded,
            size: (width * 0.24).clamp(9.0, 15.0),
            color: ArcadeColors.cyan,
          ),
        ),
      ),
    );
  }
}

class _NeonCardBackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final inset = math.max(3.0, size.width * 0.09);
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final borderPaint = Paint()
      ..color = ArcadeColors.cyan.withValues(alpha: 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      borderPaint,
    );

    final gridPaint = Paint()
      ..color = ArcadeColors.violet.withValues(alpha: 0.22)
      ..strokeWidth = 0.8;

    const step = 7.0;
    for (double x = rect.left + step; x < rect.right; x += step) {
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), gridPaint);
    }
    for (double y = rect.top + step; y < rect.bottom; y += step) {
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Standard 5-card poker hand categories ordered weakest to strongest.
enum PokerHandCategory {
  highCard(0, 'High Card'),
  onePair(1, 'One Pair'),
  twoPair(2, 'Two Pair'),
  threeOfAKind(3, 'Three of a Kind'),
  straight(4, 'Straight'),
  flush(5, 'Flush'),
  fullHouse(6, 'Full House'),
  fourOfAKind(7, 'Four of a Kind'),
  straightFlush(8, 'Straight Flush');

  const PokerHandCategory(this.rankValue, this.label);
  final int rankValue;
  final String label;
}

/// Evaluation output containing category, readable name, tiebreakers, and comparable score.
class PokerHandResult implements Comparable<PokerHandResult> {
  const PokerHandResult({
    required this.category,
    required this.categoryName,
    required this.score,
    required this.tiebreakers,
    required this.bestFive,
  });

  final PokerHandCategory category;
  final String categoryName;
  final int score;
  final List<int> tiebreakers;
  final List<PlayingCard> bestFive;

  @override
  int compareTo(PokerHandResult other) => score.compareTo(other.score);
}

/// Evaluates best 5-card poker hand from 5 or more cards with exact tiebreakers.
abstract final class PokerHandEvaluator {
  static PokerHandResult evaluate(List<PlayingCard> cards) {
    if (cards.isEmpty) {
      return const PokerHandResult(
        category: PokerHandCategory.highCard,
        categoryName: 'High Card',
        score: 0,
        tiebreakers: <int>[],
        bestFive: <PlayingCard>[],
      );
    }
    if (cards.length < 5) {
      final sorted = DeckUtils.sortByRank(cards, aceHigh: true).reversed.toList();
      final ranks = sorted.map((c) => c.aceHighRank).toList();
      return _buildPartialResult(sorted, ranks);
    }
    if (cards.length == 5) {
      return _evaluateExactFive(cards);
    }

    PokerHandResult? best;
    final n = cards.length;
    for (int a = 0; a < n - 4; a++) {
      for (int b = a + 1; b < n - 3; b++) {
        for (int c = b + 1; c < n - 2; c++) {
          for (int d = c + 1; d < n - 1; d++) {
            for (int e = d + 1; e < n; e++) {
              final five = <PlayingCard>[
                cards[a],
                cards[b],
                cards[c],
                cards[d],
                cards[e],
              ];
              final candidate = _evaluateExactFive(five);
              if (best == null || candidate.score > best.score) {
                best = candidate;
              }
            }
          }
        }
      }
    }
    return best!;
  }

  static PokerHandResult _buildPartialResult(
    List<PlayingCard> sortedDesc,
    List<int> ranksDesc,
  ) {
    final counts = <int, int>{};
    for (final r in ranksDesc) {
      counts[r] = (counts[r] ?? 0) + 1;
    }
    final groups = counts.entries.toList()
      ..sort((a, b) {
        final cntCmp = b.value.compareTo(a.value);
        return cntCmp != 0 ? cntCmp : b.key.compareTo(a.key);
      });

    final PokerHandCategory category;
    if (groups.first.value == 4) {
      category = PokerHandCategory.fourOfAKind;
    } else if (groups.first.value == 3) {
      category = PokerHandCategory.threeOfAKind;
    } else if (groups.length >= 2 && groups[0].value == 2 && groups[1].value == 2) {
      category = PokerHandCategory.twoPair;
    } else if (groups.first.value == 2) {
      category = PokerHandCategory.onePair;
    } else {
      category = PokerHandCategory.highCard;
    }
    final ties = groups.map((e) => e.key).toList();
    return PokerHandResult(
      category: category,
      categoryName: category.label,
      score: _encodeScore(category, ties),
      tiebreakers: ties,
      bestFive: sortedDesc,
    );
  }

  static PokerHandResult _evaluateExactFive(List<PlayingCard> five) {
    final sorted = DeckUtils.sortByRank(five, aceHigh: true).reversed.toList();
    final ranks = sorted.map((c) => c.aceHighRank).toList();
    final isFlush = five.every((c) => c.suit == five.first.suit);

    final counts = <int, int>{};
    for (final r in ranks) {
      counts[r] = (counts[r] ?? 0) + 1;
    }

    final uniqueDesc = counts.keys.toList()..sort((a, b) => b.compareTo(a));
    int straightHigh = 0;
    if (uniqueDesc.length == 5) {
      if (uniqueDesc[0] - uniqueDesc[4] == 4) {
        straightHigh = uniqueDesc[0];
      } else if (uniqueDesc[0] == 14 &&
          uniqueDesc[1] == 5 &&
          uniqueDesc[2] == 4 &&
          uniqueDesc[3] == 3 &&
          uniqueDesc[4] == 2) {
        // Wheel straight (A-2-3-4-5)
        straightHigh = 5;
      }
    }

    final groups = counts.entries.toList()
      ..sort((a, b) {
        final cntCmp = b.value.compareTo(a.value);
        return cntCmp != 0 ? cntCmp : b.key.compareTo(a.key);
      });

    if (isFlush && straightHigh > 0) {
      final ties = <int>[straightHigh];
      return PokerHandResult(
        category: PokerHandCategory.straightFlush,
        categoryName: straightHigh == 14 ? 'Royal Flush' : 'Straight Flush',
        score: _encodeScore(PokerHandCategory.straightFlush, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    if (groups[0].value == 4) {
      final ties = <int>[groups[0].key, groups[1].key];
      return PokerHandResult(
        category: PokerHandCategory.fourOfAKind,
        categoryName: PokerHandCategory.fourOfAKind.label,
        score: _encodeScore(PokerHandCategory.fourOfAKind, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    if (groups[0].value == 3 && groups[1].value == 2) {
      final ties = <int>[groups[0].key, groups[1].key];
      return PokerHandResult(
        category: PokerHandCategory.fullHouse,
        categoryName: PokerHandCategory.fullHouse.label,
        score: _encodeScore(PokerHandCategory.fullHouse, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    if (isFlush) {
      return PokerHandResult(
        category: PokerHandCategory.flush,
        categoryName: PokerHandCategory.flush.label,
        score: _encodeScore(PokerHandCategory.flush, ranks),
        tiebreakers: ranks,
        bestFive: sorted,
      );
    }

    if (straightHigh > 0) {
      final ties = <int>[straightHigh];
      return PokerHandResult(
        category: PokerHandCategory.straight,
        categoryName: PokerHandCategory.straight.label,
        score: _encodeScore(PokerHandCategory.straight, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    if (groups[0].value == 3) {
      final kickers = <int>[
        groups[0].key,
        ...groups.skip(1).map((e) => e.key),
      ];
      return PokerHandResult(
        category: PokerHandCategory.threeOfAKind,
        categoryName: PokerHandCategory.threeOfAKind.label,
        score: _encodeScore(PokerHandCategory.threeOfAKind, kickers),
        tiebreakers: kickers,
        bestFive: sorted,
      );
    }

    if (groups[0].value == 2 && groups[1].value == 2) {
      final ties = <int>[groups[0].key, groups[1].key, groups[2].key];
      return PokerHandResult(
        category: PokerHandCategory.twoPair,
        categoryName: PokerHandCategory.twoPair.label,
        score: _encodeScore(PokerHandCategory.twoPair, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    if (groups[0].value == 2) {
      final ties = <int>[
        groups[0].key,
        ...groups.skip(1).map((e) => e.key),
      ];
      return PokerHandResult(
        category: PokerHandCategory.onePair,
        categoryName: PokerHandCategory.onePair.label,
        score: _encodeScore(PokerHandCategory.onePair, ties),
        tiebreakers: ties,
        bestFive: sorted,
      );
    }

    return PokerHandResult(
      category: PokerHandCategory.highCard,
      categoryName: PokerHandCategory.highCard.label,
      score: _encodeScore(PokerHandCategory.highCard, ranks),
      tiebreakers: ranks,
      bestFive: sorted,
    );
  }

  static int _encodeScore(PokerHandCategory category, List<int> tiebreakers) {
    int score = category.rankValue;
    for (int i = 0; i < 5; i++) {
      final val = i < tiebreakers.length ? tiebreakers[i] : 0;
      score = score * 15 + val;
    }
    return score;
  }
}
