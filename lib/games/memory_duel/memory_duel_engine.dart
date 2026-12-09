import 'dart:math' as math;
import '../../core/models/game_meta.dart';

enum MemoryFlipOutcome {
  ignored,
  revealedFirst,
  matched,
  mismatched,
}

/// Pure Dart engine for 2–4 player Memory Match Duel (4×4 or 4×6).
class MemoryDuelEngine {
  MemoryDuelEngine({
    int pairCount = 8,
    int playerCount = 2,
    math.Random? random,
  })  : _pairCount = pairCount.clamp(6, 12),
        _playerCount = playerCount.clamp(2, 4) {
    _initDeck(random);
  }

  int _pairCount;
  int _playerCount;
  late List<int> symbols; // length = pairCount * 2
  late List<int?> matchedBy; // null = unmatched, 0..3 = owner player index
  int? firstIndex;
  int? secondIndex;
  int currentPlayer = 0;
  int moveCount = 0;
  int streak = 0;
  bool isFinished = false;
  int? winnerIndex;
  final Map<int, int> _botSeenSymbols = <int, int>{};

  int get pairCount => _pairCount;
  int get totalCards => _pairCount * 2;
  int get playerCount => _playerCount;
  int get cols => 4;
  int get rows => totalCards ~/ cols;
  bool get hasPendingMismatch =>
      firstIndex != null &&
      secondIndex != null &&
      symbols[firstIndex!] != symbols[secondIndex!];

  void _initDeck([math.Random? random]) {
    final rng = random ?? math.Random();
    final deck = <int>[];
    for (int s = 0; s < _pairCount; s++) {
      deck.add(s);
      deck.add(s);
    }
    deck.shuffle(rng);
    symbols = deck;
    matchedBy = List<int?>.filled(totalCards, null);
    firstIndex = null;
    secondIndex = null;
    currentPlayer = 0;
    moveCount = 0;
    streak = 0;
    isFinished = false;
    winnerIndex = null;
    _botSeenSymbols.clear();
  }

  /// Records a revealed card index into Bot memory (probabilistic by difficulty).
  void observeCardForBot(int index, BotDifficulty difficulty) {
    if (index < 0 || index >= totalCards) return;
    final recallRate = switch (difficulty) {
      BotDifficulty.easy => 0.15,
      BotDifficulty.hard => 0.65,
      BotDifficulty.superHard => 1.0,
    };
    if (math.Random().nextDouble() <= recallRate) {
      _botSeenSymbols[index] = symbols[index];
    }
  }

  /// Chooses the next card index for the Bot based on remembered pairs.
  int? chooseBotCard(BotDifficulty difficulty) {
    final hidden = <int>[
      for (int i = 0; i < totalCards; i++)
        if (matchedBy[i] == null && i != firstIndex) i,
    ];
    if (hidden.isEmpty) return null;

    // If Bot already flipped firstIndex, look for its remembered match
    if (firstIndex != null) {
      final targetSym = symbols[firstIndex!];
      for (final idx in hidden) {
        if (_botSeenSymbols[idx] == targetSym) return idx;
      }
    } else if (difficulty != BotDifficulty.easy) {
      // Look for any known matching pair in memory
      final bySymbol = <int, List<int>>{};
      for (final idx in hidden) {
        final sym = _botSeenSymbols[idx];
        if (sym != null) {
          bySymbol.putIfAbsent(sym, () => <int>[]).add(idx);
          if (bySymbol[sym]!.length >= 2) {
            return bySymbol[sym]!.first;
          }
        }
      }
    }

    // Otherwise prefer an unseen card over a known non-match
    final unseen =
        hidden.where((i) => !_botSeenSymbols.containsKey(i)).toList();
    final pool = unseen.isNotEmpty ? unseen : hidden;
    return pool[math.Random().nextInt(pool.length)];
  }

  List<int> scores() {
    final pairCounts = List<int>.filled(_playerCount, 0);
    for (final owner in matchedBy) {
      if (owner != null && owner >= 0 && owner < _playerCount) {
        pairCounts[owner]++;
      }
    }
    for (int i = 0; i < _playerCount; i++) {
      pairCounts[i] = pairCounts[i] ~/ 2;
    }
    return pairCounts;
  }

  bool isCardVisible(int index) {
    if (index < 0 || index >= totalCards) return false;
    return matchedBy[index] != null ||
        index == firstIndex ||
        index == secondIndex;
  }

  MemoryFlipOutcome flipCard(
    int index, {
    BotDifficulty botDifficulty = BotDifficulty.hard,
  }) {
    if (isFinished || hasPendingMismatch) return MemoryFlipOutcome.ignored;
    if (index < 0 || index >= totalCards) return MemoryFlipOutcome.ignored;
    if (matchedBy[index] != null || index == firstIndex) {
      return MemoryFlipOutcome.ignored;
    }

    if (firstIndex == null) {
      firstIndex = index;
      observeCardForBot(index, botDifficulty);
      return MemoryFlipOutcome.revealedFirst;
    }

    secondIndex = index;
    observeCardForBot(index, botDifficulty);
    moveCount++;

    if (symbols[firstIndex!] == symbols[secondIndex!]) {
      matchedBy[firstIndex!] = currentPlayer;
      matchedBy[secondIndex!] = currentPlayer;
      firstIndex = null;
      secondIndex = null;
      streak++;

      if (matchedBy.every((owner) => owner != null)) {
        _finishMatch();
      }
      return MemoryFlipOutcome.matched;
    } else {
      streak = 0;
      return MemoryFlipOutcome.mismatched;
    }
  }

  void resolveMismatch() {
    if (!hasPendingMismatch) return;
    firstIndex = null;
    secondIndex = null;
    currentPlayer = (currentPlayer + 1) % _playerCount;
  }

  void _finishMatch() {
    isFinished = true;
    final list = scores();
    int best = -1;
    int? bestIdx;
    bool tie = false;
    for (int i = 0; i < list.length; i++) {
      if (list[i] > best) {
        best = list[i];
        bestIdx = i;
        tie = false;
      } else if (list[i] == best) {
        tie = true;
      }
    }
    winnerIndex = tie ? null : bestIdx;
  }

  void reset({int? pairCount, int? playerCount, math.Random? random}) {
    if (pairCount != null) _pairCount = pairCount.clamp(6, 12);
    if (playerCount != null) _playerCount = playerCount.clamp(2, 4);
    _initDeck(random);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'pairCount': _pairCount,
        'playerCount': _playerCount,
        'symbols': symbols,
        'matchedBy': matchedBy,
        'firstIndex': hasPendingMismatch ? null : firstIndex,
        'currentPlayer': currentPlayer,
        'moveCount': moveCount,
        'streak': streak,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
      };

  static MemoryDuelEngine fromJson(Map<String, dynamic> json) {
    final pairCount = ((json['pairCount'] as num?) ?? 8).toInt();
    final playerCount = ((json['playerCount'] as num?) ?? 2).toInt();
    final engine = MemoryDuelEngine(
      pairCount: pairCount,
      playerCount: playerCount,
    );
    final rawSymbols = json['symbols'];
    if (rawSymbols is List && rawSymbols.length == engine.totalCards) {
      engine.symbols = rawSymbols.map((e) => (e as num).toInt()).toList();
    }
    final rawMatched = json['matchedBy'];
    if (rawMatched is List && rawMatched.length == engine.totalCards) {
      engine.matchedBy = rawMatched.map((e) => (e as num?)?.toInt()).toList();
    }
    engine.firstIndex = (json['firstIndex'] as num?)?.toInt();
    engine.secondIndex = null;
    engine.currentPlayer = ((json['currentPlayer'] as num?) ?? 0).toInt();
    engine.moveCount = ((json['moveCount'] as num?) ?? 0).toInt();
    engine.streak = ((json['streak'] as num?) ?? 0).toInt();
    engine.isFinished = (json['isFinished'] as bool?) ?? false;
    engine.winnerIndex = (json['winnerIndex'] as num?)?.toInt();
    return engine;
  }
}
