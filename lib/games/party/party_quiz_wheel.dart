import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import 'party_data.dart';
import 'party_shared.dart';

// =============================================================================
// SHARED QUIZ / PARTY LOGIC & BOT HELPERS
// =============================================================================

/// Bot decision helper for Emoji Decode.
abstract final class EmojiGuessBot {
  static double accuracyFor(BotDifficulty difficulty) => switch (difficulty) {
        BotDifficulty.easy => 0.55,
        BotDifficulty.hard => 0.78,
        BotDifficulty.superHard => 0.94,
      };

  static Duration thinkDelayFor(BotDifficulty difficulty, math.Random rng) {
    final (int minMs, int spanMs) = switch (difficulty) {
      BotDifficulty.easy => (3600, 2600),
      BotDifficulty.hard => (2100, 1700),
      BotDifficulty.superHard => (950, 1150),
    };
    return Duration(milliseconds: minMs + rng.nextInt(spanMs));
  }

  static int pickOptionIndex({
    required List<String> options,
    required String answer,
    required BotDifficulty difficulty,
    required math.Random rng,
  }) {
    final correctIdx = options.indexOf(answer);
    if (correctIdx < 0) return 0;
    if (rng.nextDouble() < accuracyFor(difficulty)) {
      return correctIdx;
    }
    final wrong = <int>[
      for (int i = 0; i < options.length; i++)
        if (i != correctIdx) i,
    ];
    return wrong[rng.nextInt(wrong.length)];
  }
}

/// Bot decision helper for Trivia Blitz.
abstract final class TriviaBlitzBot {
  static double accuracyFor(BotDifficulty difficulty) => switch (difficulty) {
        BotDifficulty.easy => 0.50,
        BotDifficulty.hard => 0.75,
        BotDifficulty.superHard => 0.92,
      };

  static Duration thinkDelayFor(BotDifficulty difficulty, math.Random rng) {
    final (int minMs, int spanMs) = switch (difficulty) {
      BotDifficulty.easy => (3500, 2800),
      BotDifficulty.hard => (1900, 1800),
      BotDifficulty.superHard => (900, 1200),
    };
    return Duration(milliseconds: minMs + rng.nextInt(spanMs));
  }

  static int pickOptionIndex({
    required int correctIndex,
    required int optionCount,
    required BotDifficulty difficulty,
    required math.Random rng,
  }) {
    if (rng.nextDouble() < accuracyFor(difficulty)) {
      return correctIndex;
    }
    final wrong = <int>[
      for (int i = 0; i < optionCount; i++)
        if (i != correctIndex) i,
    ];
    return wrong[rng.nextInt(wrong.length)];
  }
}

/// Core rules & Bot AI for Pass the Bomb.
abstract final class PassTheBombRules {
  static double randomFuseSeconds(math.Random rng) {
    return 6.0 + rng.nextDouble() * 8.0; // 6.0s to 14.0s hidden fuse
  }

  static bool isValidTypedWord(
    String raw,
    String syllable,
    Set<String> usedWords,
  ) {
    final cleaned = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (cleaned.length < 3) return false;
    if (!cleaned.contains(syllable.toLowerCase())) return false;
    if (usedWords.contains(cleaned)) return false;
    return true;
  }

  static Duration botThinkDelay(BotDifficulty difficulty, math.Random rng) {
    final (int minMs, int spanMs) = switch (difficulty) {
      BotDifficulty.easy => (2400, 2400),
      BotDifficulty.hard => (1300, 1300),
      BotDifficulty.superHard => (650, 750),
    };
    return Duration(milliseconds: minMs + rng.nextInt(spanMs));
  }

  static String pickBotWord(
    BombSyllable prompt,
    Set<String> usedWords,
    math.Random rng,
  ) {
    final unused = prompt.sampleWords
        .where((w) => !usedWords.contains(w.toLowerCase()))
        .toList();
    if (unused.isNotEmpty) {
      return unused[rng.nextInt(unused.length)];
    }
    return prompt.sampleWords[rng.nextInt(prompt.sampleWords.length)];
  }
}

// =============================================================================
// 1. EMOJI DECODE (GameId.emojiGuess)
// =============================================================================

enum _QuizPhase { asking, reveal, finished }

class EmojiGuessScreen extends StatefulWidget {
  const EmojiGuessScreen({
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
  State<EmojiGuessScreen> createState() => _EmojiGuessScreenState();
}

class _EmojiGuessScreenState extends State<EmojiGuessScreen> {
  static const int _totalRiddles = 8;
  static const double _riddleSeconds = 12.0;

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<EmojiRiddle> _riddles;
  late List<String> _options;
  int _riddleIndex = 0;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _secondsLeft = _riddleSeconds;

  int? _selectedOption;
  int _lastPointsAwarded = 0;
  bool _timedOut = false;
  _QuizPhase _phase = _QuizPhase.asking;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _tickTimer;
  Timer? _advanceTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _QuizPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.emojiGuess);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.emojiGuess,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 4);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    final pool = List<EmojiRiddle>.from(PartyData.emojiRiddles)..shuffle(_rng);
    _riddles = pool.take(_totalRiddles).toList();
    _riddleIndex = 0;
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'emoji_${DateTime.now().millisecondsSinceEpoch}';

    _loadCurrentRiddle();
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  void _loadCurrentRiddle() {
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();

    final riddle = _riddles[_riddleIndex];
    _options = <String>[riddle.answer, ...riddle.distractors]..shuffle(_rng);
    _selectedOption = null;
    _lastPointsAwarded = 0;
    _timedOut = false;
    _secondsLeft = _riddleSeconds;
    _phase = _QuizPhase.asking;

    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted || _phase != _QuizPhase.asking) {
        t.cancel();
        return;
      }
      setState(() {
        _secondsLeft = (_secondsLeft - 0.1).clamp(0.0, _riddleSeconds);
      });
      if (_secondsLeft <= 0.0) {
        t.cancel();
        _handleTimeout();
      }
    });

    if (_vsBot && _activePlayer == 1) {
      final delay = EmojiGuessBot.thinkDelayFor(_difficulty, _rng);
      _botTimer = Timer(delay, () {
        if (!mounted || _phase != _QuizPhase.asking) return;
        final pick = EmojiGuessBot.pickOptionIndex(
          options: _options,
          answer: _riddles[_riddleIndex].answer,
          difficulty: _difficulty,
          rng: _rng,
        );
        _submitOption(pick, fromBot: true);
      });
    }
  }

  void _handleTimeout() {
    if (_phase != _QuizPhase.asking) return;
    _botTimer?.cancel();
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    setState(() {
      _phase = _QuizPhase.reveal;
      _timedOut = true;
      _lastPointsAwarded = 0;
      _moveCount++;
    });
    _scheduleNextRiddle();
  }

  void _submitOption(int index, {bool fromBot = false}) {
    if (_phase != _QuizPhase.asking) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    _tickTimer?.cancel();
    _botTimer?.cancel();

    final riddle = _riddles[_riddleIndex];
    final correct = _options[index] == riddle.answer;
    final earned = correct ? 10 + _secondsLeft.ceil().clamp(0, 12) : 0;

    if (correct) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    setState(() {
      _selectedOption = index;
      _lastPointsAwarded = earned;
      _scores[_activePlayer] += earned;
      _moveCount++;
      _phase = _QuizPhase.reveal;
    });

    _scheduleNextRiddle();
  }

  void _scheduleNextRiddle() {
    _advanceTimer?.cancel();
    _advanceTimer = Timer(const Duration(milliseconds: 1150), () async {
      if (!mounted) return;
      if (_riddleIndex + 1 >= _riddles.length) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _phase = _QuizPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.emojiGuess,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _riddleIndex++;
          _activePlayer = (_activePlayer + 1) % _playerCount;
          _loadCurrentRiddle();
        });
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.emojiGuess);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final riddle = _riddles[_riddleIndex];
    final winner = PartyHelpers.computeTopScorer(_scores);

    final String banner;
    if (_phase == _QuizPhase.finished) {
      banner = 'Match Complete';
    } else if (_phase == _QuizPhase.reveal) {
      if (_timedOut) {
        banner = "TIME'S UP! Answer: ${riddle.answer}";
      } else if (_lastPointsAwarded > 0) {
        banner = '$activeName +$_lastPointsAwarded pts!';
      } else {
        banner = 'WRONG! Answer: ${riddle.answer}';
      }
    } else if (_vsBot && _activePlayer == 1) {
      banner = '$activeName is decoding...';
    } else {
      banner = '$activeName · Riddle ${_riddleIndex + 1}/$_totalRiddles';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _QuizPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _phase == _QuizPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: PartyCardFrame(
            accentColor: activeColor,
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: meta.accentColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: meta.accentColor.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        riddle.category.toUpperCase(),
                        style: TextStyle(
                          color: meta.accentColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'RIDDLE ${_riddleIndex + 1} / $_totalRiddles',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PartyTimerBar(
                  secondsLeft: _secondsLeft,
                  totalSeconds: _riddleSeconds,
                  accentColor: activeColor,
                  label: 'SPEED BONUS +${_secondsLeft.ceil()}',
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 22,
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      riddle.emojis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 52, height: 1.15),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...List<Widget>.generate(_options.length, (i) {
                  final text = _options[i];
                  final isCorrect = text == riddle.answer;
                  final isSelected = _selectedOption == i;

                  Color bg = ArcadeColors.bgElevated;
                  Color border = ArcadeColors.borderSubtle;
                  Color fg = ArcadeColors.textPrimary;
                  IconData? trailing;

                  if (_phase == _QuizPhase.reveal) {
                    if (isCorrect) {
                      bg = ArcadeColors.emerald.withValues(alpha: 0.22);
                      border = ArcadeColors.emerald;
                      fg = ArcadeColors.emerald;
                      trailing = Icons.check_circle_rounded;
                    } else if (isSelected) {
                      bg = ArcadeColors.coral.withValues(alpha: 0.22);
                      border = ArcadeColors.coral;
                      fg = ArcadeColors.coral;
                      trailing = Icons.cancel_rounded;
                    }
                  }

                  return Padding(
                    padding: EdgeInsets.only(bottom: i < 3 ? 10 : 0),
                    child: Material(
                      color: bg,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _phase == _QuizPhase.asking
                            ? () => _submitOption(i)
                            : null,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: border, width: 1.5),
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: border.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  String.fromCharCode(65 + i),
                                  style: TextStyle(
                                    color: _phase == _QuizPhase.reveal
                                        ? fg
                                        : activeColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  text,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (trailing != null)
                                Icon(trailing, color: fg, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 2. PASS THE BOMB (GameId.passTheBomb) — 2–6P Hot Potato / vs Bot
// =============================================================================

enum _BombPhase { ready, ticking, exploded, finished }

class PassTheBombScreen extends StatefulWidget {
  const PassTheBombScreen({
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
  State<PassTheBombScreen> createState() => _PassTheBombScreenState();
}

class _PassTheBombScreenState extends State<PassTheBombScreen>
    with SingleTickerProviderStateMixin {
  static const int _startingLives = 3;

  final math.Random _rng = math.Random();
  final TextEditingController _wordController = TextEditingController();
  final FocusNode _wordFocus = FocusNode();

  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _lives;
  late Set<int> _eliminated;
  late List<BombSyllable> _deck;
  int _deckIndex = 0;
  final Set<String> _usedWords = <String>{};

  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  int _roundNumber = 1;
  double _fuseSeconds = 9.0;
  double _fuseRemaining = 9.0;
  bool _showHints = false;
  String? _feedbackMessage;
  Color _feedbackColor = ArcadeColors.cyan;

  _BombPhase _phase = _BombPhase.ready;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  late AnimationController _pulseCtrl;
  Timer? _clockTimer;
  Timer? _fuseTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..repeat(reverse: true);
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _BombPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.passTheBomb);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _fuseTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.passTheBomb,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 6);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _lives = List<int>.filled(_playerCount, _startingLives);
    _eliminated = <int>{};
    _deck = List<BombSyllable>.from(PartyData.bombSyllables)..shuffle(_rng);
    _deckIndex = 0;
    _usedWords.clear();
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _roundNumber = 1;
    _showHints = false;
    _feedbackMessage = null;
    _phase = _BombPhase.ready;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _wordController.clear();
    _sessionId = 'bomb_${DateTime.now().millisecondsSinceEpoch}';
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  BombSyllable get _currentPrompt => _deck[_deckIndex % _deck.length];

  void _startRound() {
    _fuseTimer?.cancel();
    _botTimer?.cancel();
    _wordController.clear();
    _usedWords.clear();

    final fuse = PassTheBombRules.randomFuseSeconds(_rng);
    setState(() {
      _fuseSeconds = fuse;
      _fuseRemaining = fuse;
      _showHints = false;
      _feedbackMessage = null;
      _phase = _BombPhase.ticking;
      if (_eliminated.contains(_activePlayer)) {
        _activePlayer = _nextAlivePlayer(_activePlayer);
      }
    });

    int tickCounter = 0;
    _fuseTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted || _phase != _BombPhase.ticking) {
        t.cancel();
        return;
      }
      tickCounter++;
      if (tickCounter % 6 == 0) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
      setState(() {
        _fuseRemaining = (_fuseRemaining - 0.1).clamp(0.0, _fuseSeconds);
      });
      if (_fuseRemaining <= 0.0) {
        t.cancel();
        _triggerExplosion();
      }
    });

    _scheduleBotIfNeeded();
  }

  int _nextAlivePlayer(int fromIndex) {
    for (int step = 1; step <= _playerCount; step++) {
      final candidate = (fromIndex + step) % _playerCount;
      if (!_eliminated.contains(candidate)) return candidate;
    }
    return fromIndex;
  }

  void _scheduleBotIfNeeded() {
    _botTimer?.cancel();
    if (_phase != _BombPhase.ticking) return;
    if (!_vsBot || _activePlayer != 1) return;

    final delay = PassTheBombRules.botThinkDelay(_difficulty, _rng);
    _botTimer = Timer(delay, () {
      if (!mounted || _phase != _BombPhase.ticking || _activePlayer != 1) {
        return;
      }
      final word = PassTheBombRules.pickBotWord(
        _currentPrompt,
        _usedWords,
        _rng,
      );
      _usedWords.add(word.toLowerCase());
      _passBomb(
        fromBot: true,
        bannerText: 'Bot said "${word.toUpperCase()}"!',
      );
    });
  }

  void _submitTypedWord() {
    if (_phase != _BombPhase.ticking) return;
    if (_vsBot && _activePlayer == 1) return;

    final raw = _wordController.text;
    final syl = _currentPrompt.syllable;
    if (!PassTheBombRules.isValidTypedWord(raw, syl, _usedWords)) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _feedbackMessage = 'Type a new word containing "$syl"!';
        _feedbackColor = ArcadeColors.coral;
      });
      return;
    }

    final clean = raw.trim().toUpperCase();
    _usedWords.add(clean.toLowerCase());
    _wordController.clear();
    _passBomb(bannerText: 'Passed with "$clean"!');
  }

  void _passBomb({bool fromBot = false, String? bannerText}) {
    if (_phase != _BombPhase.ticking) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    _botTimer?.cancel();
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);

    setState(() {
      _moveCount++;
      _activePlayer = _nextAlivePlayer(_activePlayer);
      _deckIndex++;
      if (_deckIndex >= _deck.length) {
        _deck.shuffle(_rng);
        _deckIndex = 0;
      }
      _wordController.clear();
      _feedbackMessage = bannerText ?? 'Bomb passed! Say a new word!';
      _feedbackColor = ArcadeColors.emerald;
    });

    _scheduleBotIfNeeded();
  }

  Future<void> _triggerExplosion() async {
    _botTimer?.cancel();
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);

    final victim = _activePlayer;
    final victimName = PartyHelpers.playerName(
      victim,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );

    setState(() {
      _lives[victim] = (_lives[victim] - 1).clamp(0, _startingLives);
      if (_lives[victim] == 0) {
        _eliminated.add(victim);
      }
      _phase = _BombPhase.exploded;
      _feedbackMessage = _lives[victim] == 0
          ? 'BOOM! $victimName was knocked out!'
          : 'BOOM! $victimName lost a life!';
      _feedbackColor = ArcadeColors.coral;
    });

    final alive = <int>[
      for (int i = 0; i < _playerCount; i++)
        if (!_eliminated.contains(i)) i,
    ];

    if (alive.length <= 1) {
      final winner = alive.isEmpty ? null : alive.first;
      setState(() {
        _phase = _BombPhase.finished;
        _showVictoryOverlay = true;
      });
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.passTheBomb,
        sessionId: _sessionId,
        playerCount: _playerCount,
        vsBot: _vsBot,
        difficulty: _difficulty,
        moveCount: _moveCount,
        scores: _lives,
        winnerIndex: winner,
        durationSeconds: _elapsedSeconds,
      );
      if (mounted) setState(() => _isNewHighScore = isHigh);
    }
  }

  void _advanceAfterExplosion() {
    if (_phase != _BombPhase.exploded) return;
    setState(() {
      _roundNumber++;
      _activePlayer = _nextAlivePlayer(_activePlayer);
      _deckIndex++;
      if (_deckIndex >= _deck.length) {
        _deck.shuffle(_rng);
        _deckIndex = 0;
      }
    });
    _startRound();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _clockTimer?.cancel();
    _fuseTimer?.cancel();
    _botTimer?.cancel();
    _wordController.dispose();
    _wordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.passTheBomb);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final alive = <int>[
      for (int i = 0; i < _playerCount; i++)
        if (!_eliminated.contains(i)) i,
    ];
    final winner = alive.length == 1
        ? alive.first
        : PartyHelpers.computeTopScorer(_lives, eliminated: _eliminated);

    final prompt = _currentPrompt;
    final String banner;
    if (_phase == _BombPhase.ready) {
      banner = 'Round $_roundNumber · Tap Start to light the fuse!';
    } else if (_phase == _BombPhase.ticking) {
      banner = _vsBot && _activePlayer == 1
          ? 'Bot is thinking of a "${prompt.syllable}" word...'
          : '$activeName holds the bomb!';
    } else if (_phase == _BombPhase.exploded) {
      banner = _feedbackMessage ?? 'BOOM!';
    } else {
      banner = 'Last Survivor Wins!';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _lives,
      eliminatedPlayers: _eliminated,
      scoreUnit: ' ♥',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _BombPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _lives,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
        unit: 'lives',
      ),
      statusBanner: _phase == _BombPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_playerCount > 4) ...<Widget>[
                PartyExtendedScoreStrip(
                  playerCount: _playerCount,
                  activePlayer: _activePlayer,
                  scores: _lives,
                  playerNames: _playerNames,
                  vsBot: _vsBot,
                  difficulty: _difficulty,
                  eliminated: _eliminated,
                  unit: ' ♥',
                ),
                const SizedBox(height: 10),
              ],
              PartyCardFrame(
                accentColor:
                    _phase == _BombPhase.exploded ? ArcadeColors.coral : activeColor,
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    // Top status row
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: (_phase == _BombPhase.exploded
                                    ? ArcadeColors.coral
                                    : ArcadeColors.amber)
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: (_phase == _BombPhase.exploded
                                      ? ArcadeColors.coral
                                      : ArcadeColors.amber)
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            _phase == _BombPhase.ticking
                                ? 'HIDDEN FUSE TICKING'
                                : _phase == _BombPhase.exploded
                                    ? 'DETONATED!'
                                    : 'ROUND $_roundNumber',
                            style: TextStyle(
                              color: _phase == _BombPhase.exploded
                                  ? ArcadeColors.coral
                                  : ArcadeColors.amber,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List<Widget>.generate(_startingLives, (h) {
                            final aliveHeart = h < _lives[_activePlayer];
                            return Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Icon(
                                aliveHeart
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                size: 18,
                                color: aliveHeart
                                    ? ArcadeColors.coral
                                    : ArcadeColors.textMuted,
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Animated pulsing bomb with glowing 2-letter syllable
                    AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (context, _) {
                        final pulse = _phase == _BombPhase.ticking
                            ? _pulseCtrl.value
                            : 0.0;
                        return SizedBox(
                          width: 170,
                          height: 170,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              CustomPaint(
                                size: const Size(170, 170),
                                painter: _BombFusePainter(
                                  pulse: pulse,
                                  exploded: _phase == _BombPhase.exploded,
                                  accentColor: activeColor,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: 22),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      _phase == _BombPhase.ready
                                          ? '??'
                                          : prompt.syllable,
                                      style: TextStyle(
                                        color: _phase == _BombPhase.exploded
                                            ? ArcadeColors.coral
                                            : Colors.white,
                                        fontSize: 40,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 2,
                                        shadows: <Shadow>[
                                          Shadow(
                                            color: (_phase == _BombPhase.exploded
                                                    ? ArcadeColors.coral
                                                    : activeColor)
                                                .withValues(alpha: 0.9),
                                            blurRadius: 16,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      _phase == _BombPhase.exploded
                                          ? 'BOOM!'
                                          : 'SYLLABLE',
                                      style: const TextStyle(
                                        color: ArcadeColors.textSecondary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    if (_feedbackMessage != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _feedbackMessage!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _feedbackColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (_phase == _BombPhase.ready) ...<Widget>[
                      const Text(
                        'Say a real word containing the 2-letter prompt (or type it) and pass the bomb before the hidden 6–14s fuse blows!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ArcadeButton(
                          label: 'LIGHT THE FUSE',
                          icon: Icons.local_fire_department_rounded,
                          color: ArcadeColors.coral,
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onPressed: _startRound,
                        ),
                      ),
                    ] else if (_phase == _BombPhase.ticking) ...<Widget>[
                      if (!(_vsBot && _activePlayer == 1)) ...<Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                controller: _wordController,
                                focusNode: _wordFocus,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submitTypedWord(),
                                style: const TextStyle(
                                  color: ArcadeColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                                decoration: InputDecoration(
                                  hintText:
                                      'Optional: type "${prompt.syllable}" word',
                                  hintStyle: const TextStyle(
                                    color: ArcadeColors.textMuted,
                                    fontSize: 13,
                                  ),
                                  filled: true,
                                  fillColor: ArcadeColors.bgElevated,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: ArcadeColors.borderSubtle,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: ArcadeColors.borderSubtle,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: activeColor,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ArcadeButton(
                              label: 'CHECK',
                              compact: true,
                              color: ArcadeColors.emerald,
                              hapticsEnabled: widget.cache.hapticsEnabled,
                              onPressed: _submitTypedWord,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ArcadeButton(
                            label: 'PASS BOMB',
                            icon: Icons.bolt_rounded,
                            color: activeColor,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: () => _passBomb(),
                          ),
                        ),
                      ] else
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: ArcadeColors.bgElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: activeColor.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            'Bot (${_difficulty.label}) is thinking...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: activeColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                    ] else if (_phase == _BombPhase.exploded) ...<Widget>[
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: <Widget>[
                          ArcadeButton(
                            label: _showHints ? 'HIDE HINTS' : 'HINT WORD',
                            icon: Icons.lightbulb_outline_rounded,
                            color: ArcadeColors.amber,
                            outlined: true,
                            compact: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: () =>
                                setState(() => _showHints = !_showHints),
                          ),
                          ArcadeButton(
                            label: 'NEXT ROUND',
                            icon: Icons.arrow_forward_rounded,
                            color: ArcadeColors.cyan,
                            compact: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: _advanceAfterExplosion,
                          ),
                        ],
                      ),
                      if (_showHints) ...<Widget>[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: prompt.sampleWords.map((w) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: ArcadeColors.amber.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: ArcadeColors.amber.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                w,
                                style: const TextStyle(
                                  color: ArcadeColors.amber,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BombFusePainter extends CustomPainter {
  const _BombFusePainter({
    required this.pulse,
    required this.exploded,
    required this.accentColor,
  });

  final double pulse;
  final bool exploded;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2 + 12;
    final baseRadius = size.width * 0.34 + (exploded ? 8 : pulse * 4.5);

    if (exploded) {
      // Jagged neon blast rays
      final blastPaint = Paint()
        ..color = ArcadeColors.coral.withValues(alpha: 0.32)
        ..style = PaintingStyle.fill;
      final rayPath = Path();
      const rays = 14;
      for (int i = 0; i < rays * 2; i++) {
        final angle = i * math.pi / rays;
        final r = i.isEven ? size.width * 0.48 : size.width * 0.28;
        final x = cx + math.cos(angle) * r;
        final y = cy + math.sin(angle) * r;
        if (i == 0) {
          rayPath.moveTo(x, y);
        } else {
          rayPath.lineTo(x, y);
        }
      }
      rayPath.close();
      canvas.drawPath(rayPath, blastPaint);
    }

    // Outer glow ring
    final glowColor = exploded ? ArcadeColors.coral : accentColor;
    canvas.drawCircle(
      Offset(cx, cy),
      baseRadius + 10,
      Paint()
        ..color = glowColor.withValues(alpha: 0.18 + pulse * 0.15)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );

    // Fuse cap & curved fuse cord
    if (!exploded) {
      final capRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy - baseRadius + 1),
          width: 24,
          height: 12,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        capRect,
        Paint()..color = ArcadeColors.bgElevated,
      );
      canvas.drawRRect(
        capRect,
        Paint()
          ..color = accentColor.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );

      final fusePath = Path()
        ..moveTo(cx, cy - baseRadius - 4)
        ..quadraticBezierTo(
          cx + 16,
          cy - baseRadius - 24,
          cx + 34,
          cy - baseRadius - 18,
        );
      canvas.drawPath(
        fusePath,
        Paint()
          ..color = ArcadeColors.amber
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );

      // Fuse spark
      final sparkPos = Offset(cx + 34, cy - baseRadius - 18);
      canvas.drawCircle(
        sparkPos,
        6 + pulse * 5,
        Paint()
          ..color = ArcadeColors.coral.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        sparkPos,
        3.5 + pulse * 2,
        Paint()..color = ArcadeColors.amber,
      );
      for (int s = 0; s < 4; s++) {
        final a = s * (math.pi / 2) + pulse * math.pi;
        canvas.drawLine(
          sparkPos,
          sparkPos + Offset(math.cos(a) * 9, math.sin(a) * 9),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.85)
            ..strokeWidth = 1.5,
        );
      }
    }

    // Bomb sphere body
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.35),
        colors: <Color>[
          ArcadeColors.bgElevated,
          exploded ? const Color(0xFF3E1824) : const Color(0xFF10172A),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: baseRadius));
    canvas.drawCircle(Offset(cx, cy), baseRadius, bodyPaint);
    canvas.drawCircle(
      Offset(cx, cy),
      baseRadius,
      Paint()
        ..color = glowColor.withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _BombFusePainter oldDelegate) {
    return oldDelegate.pulse != pulse ||
        oldDelegate.exploded != exploded ||
        oldDelegate.accentColor != accentColor;
  }
}

// =============================================================================
// 3. COLOR STROOP (GameId.stroopTrap) — 20s Ink-vs-Word Reflex Blitz
// =============================================================================

class _StroopChoice {
  const _StroopChoice(this.label, this.color);
  final String label;
  final Color color;
}

enum _StroopPhase { ready, playing, roundDone, finished }

class StroopTrapScreen extends StatefulWidget {
  const StroopTrapScreen({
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
  State<StroopTrapScreen> createState() => _StroopTrapScreenState();
}

class _StroopTrapScreenState extends State<StroopTrapScreen> {
  static const double _roundSeconds = 20.0;
  static const List<_StroopChoice> _palette = <_StroopChoice>[
    _StroopChoice('RED', ArcadeColors.coral),
    _StroopChoice('CYAN', ArcadeColors.cyan),
    _StroopChoice('AMBER', ArcadeColors.amber),
    _StroopChoice('GREEN', ArcadeColors.emerald),
    _StroopChoice('VIOLET', ArcadeColors.violet),
  ];

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  int _activePlayer = 0;
  int _wordIndex = 0;
  int _inkIndex = 1;
  int _streak = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _secondsLeft = _roundSeconds;
  String? _deltaFeedback;
  Color _deltaColor = ArcadeColors.emerald;

  _StroopPhase _phase = _StroopPhase.ready;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _roundTimer;
  Timer? _botTimer;
  Timer? _transitionTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _StroopPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.stroopTrap);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _roundTimer?.cancel();
    _botTimer?.cancel();
    _transitionTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.stroopTrap,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 4);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _streak = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _secondsLeft = _roundSeconds;
    _deltaFeedback = null;
    _phase = _StroopPhase.ready;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'stroop_${DateTime.now().millisecondsSinceEpoch}';
    _rollPrompt();
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  void _rollPrompt() {
    final w = _rng.nextInt(_palette.length);
    int ink = _rng.nextInt(_palette.length - 1);
    if (ink >= w) ink++;
    _wordIndex = w;
    _inkIndex = ink;
  }

  int get _multiplier => 1 + (_streak ~/ 3).clamp(0, 3);

  void _startPlayerTurn() {
    _roundTimer?.cancel();
    _botTimer?.cancel();

    setState(() {
      _streak = 0;
      _secondsLeft = _roundSeconds;
      _deltaFeedback = null;
      _phase = _StroopPhase.playing;
      _rollPrompt();
    });

    _roundTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted || _phase != _StroopPhase.playing) {
        t.cancel();
        return;
      }
      setState(() {
        _secondsLeft = (_secondsLeft - 0.1).clamp(0.0, _roundSeconds);
      });
      if (_secondsLeft <= 0.0) {
        t.cancel();
        _finishPlayerTurn();
      }
    });

    if (_vsBot && _activePlayer == 1) {
      _scheduleBotTap();
    }
  }

  void _scheduleBotTap() {
    _botTimer?.cancel();
    if (_phase != _StroopPhase.playing || !_vsBot || _activePlayer != 1) return;

    final (int baseMs, int jitterMs, double acc) = switch (_difficulty) {
      BotDifficulty.easy => (1250, 380, 0.65),
      BotDifficulty.hard => (760, 240, 0.85),
      BotDifficulty.superHard => (470, 140, 0.96),
    };
    final wait = Duration(milliseconds: baseMs + _rng.nextInt(jitterMs));
    _botTimer = Timer(wait, () {
      if (!mounted || _phase != _StroopPhase.playing || _activePlayer != 1) {
        return;
      }
      final hit = _rng.nextDouble() < acc;
      final choice = hit
          ? _inkIndex
          : ((_inkIndex + 1 + _rng.nextInt(_palette.length - 1)) %
              _palette.length);
      _handleColorTap(choice, fromBot: true);
      if (_phase == _StroopPhase.playing) {
        _scheduleBotTap();
      }
    });
  }

  void _handleColorTap(int colorIdx, {bool fromBot = false}) {
    if (_phase != _StroopPhase.playing) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    _moveCount++;
    if (colorIdx == _inkIndex) {
      final mult = _multiplier;
      final pts = 10 * mult;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _scores[_activePlayer] += pts;
        _streak++;
        _deltaFeedback = '+$pts ($mult×)';
        _deltaColor = ArcadeColors.emerald;
        _rollPrompt();
      });
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _scores[_activePlayer] = math.max(0, _scores[_activePlayer] - 5);
        _streak = 0;
        _deltaFeedback = '-5 WRONG';
        _deltaColor = ArcadeColors.coral;
        _rollPrompt();
      });
    }
  }

  void _finishPlayerTurn() {
    _botTimer?.cancel();
    _roundTimer?.cancel();
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);

    setState(() {
      _phase = _StroopPhase.roundDone;
    });

    _transitionTimer?.cancel();
    _transitionTimer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted) return;
      if (_activePlayer + 1 >= _playerCount) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _phase = _StroopPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.stroopTrap,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _activePlayer++;
          _secondsLeft = _roundSeconds;
          _streak = 0;
          _deltaFeedback = null;
          _phase = _StroopPhase.ready;
        });
        if (_vsBot && _activePlayer == 1) {
          _startPlayerTurn();
        }
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _roundTimer?.cancel();
    _botTimer?.cancel();
    _transitionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.stroopTrap);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final winner = PartyHelpers.computeTopScorer(_scores);

    final String banner;
    if (_phase == _StroopPhase.ready) {
      banner = '$activeName: Tap INK color, ignore the word!';
    } else if (_phase == _StroopPhase.playing) {
      banner = _vsBot && _activePlayer == 1
          ? 'Bot blitz in progress...'
          : '$activeName · Streak $_streak ($_multiplier×)';
    } else if (_phase == _StroopPhase.roundDone) {
      banner = '$activeName finished: ${_scores[_activePlayer]} pts';
    } else {
      banner = 'Match Complete';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _StroopPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _phase == _StroopPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: PartyCardFrame(
            accentColor: activeColor,
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PartyTimerBar(
                  secondsLeft: _secondsLeft,
                  totalSeconds: _roundSeconds,
                  accentColor: activeColor,
                  label: '$activeName · 20s BLITZ',
                ),
                const SizedBox(height: 16),
                if (_phase == _StroopPhase.ready) ...<Widget>[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 26,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Icon(
                          Icons.psychology_rounded,
                          color: activeColor,
                          size: 46,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${activeName.toUpperCase()}\'S TURN',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Tap the button matching the INK COLOR — never the written word!\n+10 base × streak multiplier, -5 per wrong tap.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ArcadeButton(
                      label: 'START 20s ROUND',
                      icon: Icons.play_arrow_rounded,
                      color: activeColor,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: _startPlayerTurn,
                    ),
                  ),
                ] else ...<Widget>[
                  // Conflicting Ink vs Word display
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 28,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _palette[_inkIndex].color.withValues(alpha: 0.5),
                        width: 1.6,
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: ArcadeColors.amber.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$_multiplier× STREAK ($_streak)',
                                style: const TextStyle(
                                  color: ArcadeColors.amber,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            if (_deltaFeedback != null)
                              Text(
                                _deltaFeedback!,
                                style: TextStyle(
                                  color: _deltaColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'TAP THE INK COLOR',
                          style: TextStyle(
                            color: ArcadeColors.textMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _palette[_wordIndex].label,
                            style: TextStyle(
                              color: _palette[_inkIndex].color,
                              fontSize: 50,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 2.5,
                              shadows: <Shadow>[
                                Shadow(
                                  color: _palette[_inkIndex]
                                      .color
                                      .withValues(alpha: 0.45),
                                  blurRadius: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // 5 ink color buttons
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: List<Widget>.generate(_palette.length, (i) {
                      final c = _palette[i];
                      return SizedBox(
                        width: 118,
                        child: Material(
                          color: c.color.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _phase == _StroopPhase.playing
                                ? () => _handleColorTap(i)
                                : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 13,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: c.color, width: 1.8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                      color: c.color,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      c.label,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.color,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 4. ODD ONE OUT (GameId.oddOneOut) — 3x3 -> 4x4 -> 5x5 Visual Anomaly Hunt
// =============================================================================

enum _OddShapeKind {
  circle,
  triangle,
  square,
  diamond,
  pentagon,
  hexagon,
  star,
  cross,
}

enum _OddAnomalyKind { shade, shape, rotation }

class _OddPuzzle {
  const _OddPuzzle({
    required this.gridSize,
    required this.oddIndex,
    required this.baseShape,
    required this.oddShape,
    required this.baseColor,
    required this.oddColor,
    required this.baseRotation,
    required this.oddRotation,
    required this.anomalyLabel,
  });

  final int gridSize;
  final int oddIndex;
  final _OddShapeKind baseShape;
  final _OddShapeKind oddShape;
  final Color baseColor;
  final Color oddColor;
  final double baseRotation;
  final double oddRotation;
  final String anomalyLabel;
}

abstract final class _OddOneOutGenerator {
  static const List<Color> _palette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
  ];

  static _OddPuzzle generate(int level, math.Random rng) {
    final int gridSize = level <= 2 ? 3 : (level <= 5 ? 4 : 5);
    final int total = gridSize * gridSize;
    final int oddIndex = rng.nextInt(total);
    final Color baseColor = _palette[rng.nextInt(_palette.length)];

    final anomaly = _OddAnomalyKind.values[rng.nextInt(3)];
    switch (anomaly) {
      case _OddAnomalyKind.shade:
        final shape =
            _OddShapeKind.values[rng.nextInt(_OddShapeKind.values.length)];
        final hsl = HSLColor.fromColor(baseColor);
        final delta = (0.20 - (level * 0.012)).clamp(0.11, 0.20);
        final dir = hsl.lightness > 0.55 ? -1.0 : 1.0;
        final oddColor = hsl
            .withLightness((hsl.lightness + dir * delta).clamp(0.2, 0.88))
            .withSaturation((hsl.saturation - 0.14).clamp(0.35, 1.0))
            .toColor();
        return _OddPuzzle(
          gridSize: gridSize,
          oddIndex: oddIndex,
          baseShape: shape,
          oddShape: shape,
          baseColor: baseColor,
          oddColor: oddColor,
          baseRotation: 0,
          oddRotation: 0,
          anomalyLabel: 'SUBTLE SHADE',
        );

      case _OddAnomalyKind.shape:
        final baseShape =
            _OddShapeKind.values[rng.nextInt(_OddShapeKind.values.length)];
        _OddShapeKind oddShape =
            _OddShapeKind.values[rng.nextInt(_OddShapeKind.values.length)];
        while (oddShape == baseShape) {
          oddShape =
              _OddShapeKind.values[rng.nextInt(_OddShapeKind.values.length)];
        }
        return _OddPuzzle(
          gridSize: gridSize,
          oddIndex: oddIndex,
          baseShape: baseShape,
          oddShape: oddShape,
          baseColor: baseColor,
          oddColor: baseColor,
          baseRotation: 0,
          oddRotation: 0,
          anomalyLabel: 'SHAPE SHIFT',
        );

      case _OddAnomalyKind.rotation:
        const directional = <_OddShapeKind>[
          _OddShapeKind.triangle,
          _OddShapeKind.pentagon,
          _OddShapeKind.star,
          _OddShapeKind.cross,
        ];
        final shape = directional[rng.nextInt(directional.length)];
        final baseRot = rng.nextInt(4) * (math.pi / 2);
        final deltaRot = shape == _OddShapeKind.cross
            ? math.pi / 4
            : (shape == _OddShapeKind.triangle ? math.pi : math.pi / 5);
        return _OddPuzzle(
          gridSize: gridSize,
          oddIndex: oddIndex,
          baseShape: shape,
          oddShape: shape,
          baseColor: baseColor,
          oddColor: baseColor,
          baseRotation: baseRot,
          oddRotation: baseRot + deltaRot,
          anomalyLabel: 'ROTATED TILE',
        );
    }
  }
}

enum _OddPhase { ready, playing, roundDone, finished }

class OddOneOutScreen extends StatefulWidget {
  const OddOneOutScreen({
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
  State<OddOneOutScreen> createState() => _OddOneOutScreenState();
}

class _OddOneOutScreenState extends State<OddOneOutScreen> {
  static const double _roundSeconds = 25.0;

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late _OddPuzzle _puzzle;
  int _activePlayer = 0;
  int _level = 1;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _secondsLeft = _roundSeconds;
  int? _wrongTile;
  String? _deltaFeedback;
  Color _deltaColor = ArcadeColors.emerald;

  _OddPhase _phase = _OddPhase.ready;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _roundTimer;
  Timer? _botTimer;
  Timer? _transitionTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _OddPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.oddOneOut);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _roundTimer?.cancel();
    _botTimer?.cancel();
    _transitionTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.oddOneOut,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 4);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _level = 1;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _secondsLeft = _roundSeconds;
    _wrongTile = null;
    _deltaFeedback = null;
    _phase = _OddPhase.ready;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _puzzle = _OddOneOutGenerator.generate(_level, _rng);
    _sessionId = 'oddone_${DateTime.now().millisecondsSinceEpoch}';
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  void _startPlayerTurn() {
    _roundTimer?.cancel();
    _botTimer?.cancel();

    setState(() {
      _level = 1;
      _secondsLeft = _roundSeconds;
      _wrongTile = null;
      _deltaFeedback = null;
      _puzzle = _OddOneOutGenerator.generate(_level, _rng);
      _phase = _OddPhase.playing;
    });

    _roundTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted || _phase != _OddPhase.playing) {
        t.cancel();
        return;
      }
      setState(() {
        _secondsLeft = (_secondsLeft - 0.1).clamp(0.0, _roundSeconds);
      });
      if (_secondsLeft <= 0.0) {
        t.cancel();
        _finishPlayerTurn();
      }
    });

    if (_vsBot && _activePlayer == 1) {
      _scheduleBotPick();
    }
  }

  void _scheduleBotPick() {
    _botTimer?.cancel();
    if (_phase != _OddPhase.playing || !_vsBot || _activePlayer != 1) return;

    final (int baseMs, int spanMs, double acc) = switch (_difficulty) {
      BotDifficulty.easy => (2100, 1200, 0.70),
      BotDifficulty.hard => (1250, 850, 0.88),
      BotDifficulty.superHard => (700, 550, 0.96),
    };
    _botTimer = Timer(Duration(milliseconds: baseMs + _rng.nextInt(spanMs)), () {
      if (!mounted || _phase != _OddPhase.playing || _activePlayer != 1) return;
      final total = _puzzle.gridSize * _puzzle.gridSize;
      final hit = _rng.nextDouble() < acc;
      final pick = hit
          ? _puzzle.oddIndex
          : ((_puzzle.oddIndex + 1 + _rng.nextInt(total - 1)) % total);
      _handleTileTap(pick, fromBot: true);
      if (_phase == _OddPhase.playing) {
        _scheduleBotPick();
      }
    });
  }

  void _handleTileTap(int idx, {bool fromBot = false}) {
    if (_phase != _OddPhase.playing) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    _moveCount++;
    if (idx == _puzzle.oddIndex) {
      final pts = 10 + _level * 2;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _scores[_activePlayer] += pts;
        _level++;
        _wrongTile = null;
        _deltaFeedback = '+$pts (LVL $_level)';
        _deltaColor = ArcadeColors.emerald;
        _puzzle = _OddOneOutGenerator.generate(_level, _rng);
      });
    } else {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _wrongTile = idx;
        _scores[_activePlayer] = math.max(0, _scores[_activePlayer] - 5);
        _secondsLeft = (_secondsLeft - 2.0).clamp(0.0, _roundSeconds);
        _deltaFeedback = '-5 pts · -2s';
        _deltaColor = ArcadeColors.coral;
      });
      if (_secondsLeft <= 0.0) {
        _finishPlayerTurn();
      }
    }
  }

  void _finishPlayerTurn() {
    _roundTimer?.cancel();
    _botTimer?.cancel();
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);

    setState(() {
      _phase = _OddPhase.roundDone;
    });

    _transitionTimer?.cancel();
    _transitionTimer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted) return;
      if (_activePlayer + 1 >= _playerCount) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _phase = _OddPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.oddOneOut,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _activePlayer++;
          _level = 1;
          _secondsLeft = _roundSeconds;
          _wrongTile = null;
          _deltaFeedback = null;
          _puzzle = _OddOneOutGenerator.generate(_level, _rng);
          _phase = _OddPhase.ready;
        });
        if (_vsBot && _activePlayer == 1) {
          _startPlayerTurn();
        }
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _roundTimer?.cancel();
    _botTimer?.cancel();
    _transitionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.oddOneOut);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final winner = PartyHelpers.computeTopScorer(_scores);

    final String banner;
    if (_phase == _OddPhase.ready) {
      banner = '$activeName: Ready for 25s Visual Hunt!';
    } else if (_phase == _OddPhase.playing) {
      banner = _vsBot && _activePlayer == 1
          ? 'Bot scanning ${_puzzle.gridSize}×${_puzzle.gridSize} grid...'
          : 'Level $_level · ${_puzzle.gridSize}×${_puzzle.gridSize}';
    } else if (_phase == _OddPhase.roundDone) {
      banner = '$activeName reached Level $_level!';
    } else {
      banner = 'Match Complete';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _OddPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _phase == _OddPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: PartyCardFrame(
            accentColor: activeColor,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PartyTimerBar(
                  secondsLeft: _secondsLeft,
                  totalSeconds: _roundSeconds,
                  accentColor: activeColor,
                  label: '$activeName · LVL $_level',
                ),
                const SizedBox(height: 12),
                if (_phase == _OddPhase.ready) ...<Widget>[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 28,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Icon(
                          Icons.center_focus_strong_rounded,
                          color: activeColor,
                          size: 46,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${activeName.toUpperCase()}\'S TURN',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Tap the single tile that differs in shade, shape, or rotation.\nGrid grows 3×3 → 4×4 → 5×5 as you level up!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ArcadeButton(
                      label: 'START 25s HUNT',
                      icon: Icons.visibility_rounded,
                      color: activeColor,
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onPressed: _startPlayerTurn,
                    ),
                  ),
                ] else ...<Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: activeColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${_puzzle.gridSize}×${_puzzle.gridSize} · ${_puzzle.anomalyLabel}',
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (_deltaFeedback != null)
                        Text(
                          _deltaFeedback!,
                          style: TextStyle(
                            color: _deltaColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AspectRatio(
                    aspectRatio: 1,
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _puzzle.gridSize,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      itemCount: _puzzle.gridSize * _puzzle.gridSize,
                      itemBuilder: (context, idx) {
                        final isOdd = idx == _puzzle.oddIndex;
                        final isWrong = idx == _wrongTile;
                        return GestureDetector(
                          onTap: () => _handleTileTap(idx),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isWrong
                                  ? ArcadeColors.coral.withValues(alpha: 0.25)
                                  : ArcadeColors.bgElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isWrong
                                    ? ArcadeColors.coral
                                    : ArcadeColors.borderSubtle,
                                width: isWrong ? 1.8 : 1.0,
                              ),
                            ),
                            child: CustomPaint(
                              painter: _OddShapePainter(
                                shape: isOdd
                                    ? _puzzle.oddShape
                                    : _puzzle.baseShape,
                                color: isOdd
                                    ? _puzzle.oddColor
                                    : _puzzle.baseColor,
                                rotation: isOdd
                                    ? _puzzle.oddRotation
                                    : _puzzle.baseRotation,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OddShapePainter extends CustomPainter {
  const _OddShapePainter({
    required this.shape,
    required this.color,
    required this.rotation,
  });

  final _OddShapeKind shape;
  final Color color;
  final double rotation;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(cx, cy) * 0.78;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(rotation);

    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    switch (shape) {
      case _OddShapeKind.circle:
        canvas.drawCircle(Offset.zero, r, fillPaint);
        canvas.drawCircle(Offset.zero, r, strokePaint);
      case _OddShapeKind.square:
        final rect = Rect.fromCenter(
          center: Offset.zero,
          width: r * 1.65,
          height: r * 1.65,
        );
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(5));
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, strokePaint);
      case _OddShapeKind.diamond:
        final p = Path()
          ..moveTo(0, -r * 1.05)
          ..lineTo(r * 0.85, 0)
          ..lineTo(0, r * 1.05)
          ..lineTo(-r * 0.85, 0)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case _OddShapeKind.triangle:
        final p = _polygonPath(3, r * 1.05, -math.pi / 2);
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case _OddShapeKind.pentagon:
        final p = _polygonPath(5, r, -math.pi / 2);
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case _OddShapeKind.hexagon:
        final p = _polygonPath(6, r, 0);
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case _OddShapeKind.star:
        final p = Path();
        for (int i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5;
          final rad = i.isEven ? r * 1.05 : r * 0.46;
          final x = math.cos(a) * rad;
          final y = math.sin(a) * rad;
          if (i == 0) {
            p.moveTo(x, y);
          } else {
            p.lineTo(x, y);
          }
        }
        p.close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case _OddShapeKind.cross:
        final arm = r * 0.36;
        final len = r * 0.96;
        final p = Path()
          ..moveTo(-arm, -len)
          ..lineTo(arm, -len)
          ..lineTo(arm, -arm)
          ..lineTo(len, -arm)
          ..lineTo(len, arm)
          ..lineTo(arm, arm)
          ..lineTo(arm, len)
          ..lineTo(-arm, len)
          ..lineTo(-arm, arm)
          ..lineTo(-len, arm)
          ..lineTo(-len, -arm)
          ..lineTo(-arm, -arm)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
    }

    canvas.restore();
  }

  Path _polygonPath(int sides, double radius, double startAngle) {
    final path = Path();
    for (int i = 0; i < sides; i++) {
      final a = startAngle + i * (2 * math.pi / sides);
      final x = math.cos(a) * radius;
      final y = math.sin(a) * radius;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _OddShapePainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.color != color ||
        oldDelegate.rotation != rotation;
  }
}

// =============================================================================
// 5. WHEEL DUEL (GameId.spinWheel) — Physics Prize Wheel (2–6P / vs Bot)
// =============================================================================

enum _WheelEffect {
  add50,
  add30,
  add20,
  doubleScore,
  steal25,
  minus15,
  add40,
  jackpot80,
  add10,
  swapOr25,
}

class _WheelWedge {
  const _WheelWedge(this.label, this.color, this.effect);
  final String label;
  final Color color;
  final _WheelEffect effect;
}

class SpinWheelScreen extends StatefulWidget {
  const SpinWheelScreen({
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
  State<SpinWheelScreen> createState() => _SpinWheelScreenState();
}

class _SpinWheelScreenState extends State<SpinWheelScreen>
    with SingleTickerProviderStateMixin {
  static const int _spinsPerPlayer = 5;
  static const List<_WheelWedge> _wedges = <_WheelWedge>[
    _WheelWedge('+50', ArcadeColors.emerald, _WheelEffect.add50),
    _WheelWedge('+30', ArcadeColors.cyan, _WheelEffect.add30),
    _WheelWedge('+20', ArcadeColors.violet, _WheelEffect.add20),
    _WheelWedge('2×', ArcadeColors.amber, _WheelEffect.doubleScore),
    _WheelWedge('STEAL 25', ArcadeColors.coral, _WheelEffect.steal25),
    _WheelWedge('-15', Color(0xFF8E2440), _WheelEffect.minus15),
    _WheelWedge('+40', Color(0xFF0096C7), _WheelEffect.add40),
    _WheelWedge('JACKPOT +80', Color(0xFFFFB703), _WheelEffect.jackpot80),
    _WheelWedge('+10', Color(0xFF7B2CBF), _WheelEffect.add10),
    _WheelWedge('SWAP?', Color(0xFFFF6B9D), _WheelEffect.swapOr25),
  ];

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  int _activePlayer = 0;
  int _spinsCompleted = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;

  double _wheelAngle = 0.0;
  double _angularVelocity = 0.0;
  double _pointerDeflection = 0.0;
  int _lastTickSlice = -1;
  int _lastTickMs = 0;
  bool _spinning = false;
  bool _finished = false;
  String? _outcomeBanner;
  Color _outcomeColor = ArcadeColors.cyan;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  late Ticker _ticker;
  Duration? _lastFrameTime;
  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _nextTurnTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onPhysicsTick);
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.spinWheel);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _ticker.stop();
    _botTimer?.cancel();
    _nextTurnTimer?.cancel();
    _lastFrameTime = null;

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.spinWheel,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 6);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _activePlayer = 0;
    _spinsCompleted = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _wheelAngle = 0.0;
    _angularVelocity = 0.0;
    _pointerDeflection = 0.0;
    _lastTickSlice = _sliceAtAngle(_wheelAngle);
    _spinning = false;
    _finished = false;
    _outcomeBanner = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'wheel_${DateTime.now().millisecondsSinceEpoch}';
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  int _sliceAtAngle(double angle) {
    final sliceAngle = (2 * math.pi) / _wedges.length;
    final rel = ((-angle) % (2 * math.pi) + 2 * math.pi) % (2 * math.pi);
    return (rel / sliceAngle).floor() % _wedges.length;
  }

  void _launchSpin({double? customVelocity, bool fromBot = false}) {
    if (_spinning || _finished) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    final double v = customVelocity ?? (15.5 + _rng.nextDouble() * 11.0);
    setState(() {
      _spinning = true;
      _angularVelocity = v;
      _outcomeBanner = null;
      _lastTickSlice = _sliceAtAngle(_wheelAngle);
      _lastFrameTime = null;
      _moveCount++;
    });
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onPhysicsTick(Duration elapsed) {
    if (!mounted || !_spinning) {
      _ticker.stop();
      return;
    }
    final prev = _lastFrameTime;
    _lastFrameTime = elapsed;
    if (prev == null) return;

    final dt = ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    final nextAngle = _wheelAngle + _angularVelocity * dt;
    // Exponential friction decay tuned to ~3.2s spin
    final decay = math.pow(0.28, dt).toDouble();
    final nextVelocity = _angularVelocity * decay;

    final slice = _sliceAtAngle(nextAngle);
    double nextDeflection = _pointerDeflection * math.pow(0.01, dt).toDouble();
    if (slice != _lastTickSlice) {
      _lastTickSlice = slice;
      nextDeflection = 0.36;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - _lastTickMs >= 55) {
        _lastTickMs = nowMs;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
    }

    setState(() {
      _wheelAngle = nextAngle;
      _angularVelocity = nextVelocity;
      _pointerDeflection = nextDeflection;
    });

    if (_angularVelocity.abs() < 0.18) {
      _ticker.stop();
      _resolveSpinLanding();
    }
  }

  void _resolveSpinLanding() {
    final idx = _sliceAtAngle(_wheelAngle);
    final wedge = _wedges[idx];
    final p = _activePlayer;
    String msg;
    final Color msgColor = wedge.color;

    setState(() {
      _spinning = false;
      _angularVelocity = 0.0;
      _pointerDeflection = 0.0;

      switch (wedge.effect) {
        case _WheelEffect.add50:
          _scores[p] += 50;
          msg = '+50 POINTS!';
        case _WheelEffect.add30:
          _scores[p] += 30;
          msg = '+30 POINTS!';
        case _WheelEffect.add20:
          _scores[p] += 20;
          msg = '+20 POINTS!';
        case _WheelEffect.add40:
          _scores[p] += 40;
          msg = '+40 POINTS!';
        case _WheelEffect.jackpot80:
          _scores[p] += 80;
          msg = 'JACKPOT +80!';
        case _WheelEffect.add10:
          _scores[p] += 10;
          msg = '+10 POINTS!';
        case _WheelEffect.minus15:
          _scores[p] = math.max(0, _scores[p] - 15);
          msg = 'PENALTY -15!';
        case _WheelEffect.doubleScore:
          if (_scores[p] <= 0) {
            _scores[p] = 25;
            msg = '2× BOOST (+25)!';
          } else {
            _scores[p] *= 2;
            msg = '2× SCORE DOUBLED!';
          }
        case _WheelEffect.steal25:
          int target = -1;
          int best = 0;
          for (int i = 0; i < _playerCount; i++) {
            if (i != p && _scores[i] > best) {
              best = _scores[i];
              target = i;
            }
          }
          if (target >= 0 && best > 0) {
            final stolen = math.min(25, _scores[target]);
            _scores[target] -= stolen;
            _scores[p] += stolen;
            final targetName = PartyHelpers.playerName(
              target,
              vsBot: _vsBot,
              difficulty: _difficulty,
              playerNames: _playerNames,
              playerCount: _playerCount,
            );
            msg = 'STOLE $stolen FROM $targetName!';
          } else {
            _scores[p] += 25;
            msg = 'BANK BONUS +25!';
          }
        case _WheelEffect.swapOr25:
          int leader = -1;
          int leaderScore = _scores[p];
          for (int i = 0; i < _playerCount; i++) {
            if (i != p && _scores[i] > leaderScore) {
              leaderScore = _scores[i];
              leader = i;
            }
          }
          if (leader >= 0) {
            final tmp = _scores[p];
            _scores[p] = _scores[leader];
            _scores[leader] = tmp;
            final leaderName = PartyHelpers.playerName(
              leader,
              vsBot: _vsBot,
              difficulty: _difficulty,
              playerNames: _playerNames,
              playerCount: _playerCount,
            );
            msg = 'SWAPPED SCORES WITH $leaderName!';
          } else {
            _scores[p] += 25;
            msg = 'LEADER BONUS +25!';
          }
      }

      _outcomeBanner = msg;
      _outcomeColor = msgColor;
      _spinsCompleted++;
    });

    if (wedge.effect == _WheelEffect.minus15) {
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    }

    final totalSpins = _playerCount * _spinsPerPlayer;
    _nextTurnTimer?.cancel();
    _nextTurnTimer = Timer(const Duration(milliseconds: 1150), () async {
      if (!mounted) return;
      if (_spinsCompleted >= totalSpins) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _finished = true;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.spinWheel,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _activePlayer = (_activePlayer + 1) % _playerCount;
        });
        _scheduleBotSpinIfNeeded();
      }
    });
  }

  void _scheduleBotSpinIfNeeded() {
    _botTimer?.cancel();
    if (_finished || _spinning || !_vsBot || _activePlayer != 1) return;

    _botTimer = Timer(const Duration(milliseconds: 850), () {
      if (!mounted || _finished || _spinning || _activePlayer != 1) return;
      final double v = switch (_difficulty) {
        BotDifficulty.easy => 11.5 + _rng.nextDouble() * 9.0,
        BotDifficulty.hard => 16.5 + _rng.nextDouble() * 8.0,
        BotDifficulty.superHard => 20.0 + _rng.nextDouble() * 6.5,
      };
      _launchSpin(customVelocity: v, fromBot: true);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _nextTurnTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.spinWheel);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final winner = PartyHelpers.computeTopScorer(_scores);
    final totalSpins = _playerCount * _spinsPerPlayer;
    final roundNum = (_spinsCompleted ~/ _playerCount) + 1;

    final String banner;
    if (_finished) {
      banner = 'Match Complete';
    } else if (_outcomeBanner != null) {
      banner = '$activeName: $_outcomeBanner';
    } else if (_spinning) {
      banner = '$activeName spinning the wheel...';
    } else if (_vsBot && _activePlayer == 1) {
      banner = 'Bot gearing up to spin...';
    } else {
      banner =
          '$activeName · Spin ${roundNum.clamp(1, _spinsPerPlayer)}/$_spinsPerPlayer';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (_playerCount > 4) ...<Widget>[
                PartyExtendedScoreStrip(
                  playerCount: _playerCount,
                  activePlayer: _activePlayer,
                  scores: _scores,
                  playerNames: _playerNames,
                  vsBot: _vsBot,
                  difficulty: _difficulty,
                  unit: ' pts',
                ),
                const SizedBox(height: 10),
              ],
              PartyCardFrame(
                accentColor: activeColor,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'SPIN ${(_spinsCompleted + 1).clamp(1, totalSpins)} / $totalSpins',
                          style: const TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const Spacer(),
                        if (_outcomeBanner != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _outcomeColor.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _outcomeColor.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Text(
                              _outcomeBanner!,
                              style: TextStyle(
                                color: _outcomeColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Interactive flickable wheel
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final wheelSize =
                            math.min(constraints.maxWidth, 290.0);
                        return GestureDetector(
                          onPanEnd: (details) {
                            if (_spinning || _finished) return;
                            final speed =
                                details.velocity.pixelsPerSecond.distance;
                            final vel = (speed / 70.0).clamp(13.0, 28.0);
                            _launchSpin(customVelocity: vel);
                          },
                          child: SizedBox(
                            width: wheelSize,
                            height: wheelSize + 18,
                            child: Stack(
                              alignment: Alignment.bottomCenter,
                              children: <Widget>[
                                SizedBox(
                                  width: wheelSize,
                                  height: wheelSize,
                                  child: CustomPaint(
                                    painter: _NeonWheelPainter(
                                      wedges: _wedges,
                                      angle: _wheelAngle,
                                      activeColor: activeColor,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  child: CustomPaint(
                                    size: const Size(34, 34),
                                    painter: _WheelPointerPainter(
                                      deflection: _pointerDeflection,
                                      color: activeColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ArcadeButton(
                        label: _spinning
                            ? 'SPINNING...'
                            : (_vsBot && _activePlayer == 1
                                ? 'BOT SPINNING...'
                                : 'SPIN WHEEL'),
                        icon: Icons.casino_rounded,
                        color: activeColor,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: (_spinning ||
                                _finished ||
                                (_vsBot && _activePlayer == 1))
                            ? null
                            : () => _launchSpin(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NeonWheelPainter extends CustomPainter {
  const _NeonWheelPainter({
    required this.wedges,
    required this.angle,
    required this.activeColor,
  });

  final List<_WheelWedge> wedges;
  final double angle;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(center.dx, center.dy) - 8;
    final sliceAngle = (2 * math.pi) / wedges.length;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Outer neon halo
    canvas.drawCircle(
      center,
      radius + 3,
      Paint()
        ..color = activeColor.withValues(alpha: 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    for (int i = 0; i < wedges.length; i++) {
      final wedge = wedges[i];
      final startAngle = -math.pi / 2 + angle + i * sliceAngle;

      canvas.drawArc(
        rect,
        startAngle,
        sliceAngle,
        true,
        Paint()..color = wedge.color.withValues(alpha: 0.88),
      );
      canvas.drawArc(
        rect,
        startAngle,
        sliceAngle,
        true,
        Paint()
          ..color = ArcadeColors.bgDeep.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      // Draw wedge label rotated along mid-angle
      final midAngle = startAngle + sliceAngle / 2;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(midAngle);

      final tp = TextPainter(
        text: TextSpan(
          text: wedge.label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.3,
            shadows: <Shadow>[
              Shadow(color: Colors.black54, blurRadius: 4),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: radius * 0.62);

      tp.paint(canvas, Offset(radius * 0.34, -tp.height / 2));
      canvas.restore();
    }

    // Outer rim ring + pegs
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );
    for (int i = 0; i < wedges.length; i++) {
      final a = -math.pi / 2 + angle + i * sliceAngle;
      final peg = Offset(
        center.dx + math.cos(a) * (radius - 2),
        center.dy + math.sin(a) * (radius - 2),
      );
      canvas.drawCircle(peg, 3.2, Paint()..color = Colors.white);
    }

    // Center hub
    canvas.drawCircle(center, 22, Paint()..color = ArcadeColors.bgDeep);
    canvas.drawCircle(
      center,
      22,
      Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(center, 7, Paint()..color = activeColor);
  }

  @override
  bool shouldRepaint(covariant _NeonWheelPainter oldDelegate) {
    return oldDelegate.angle != angle || oldDelegate.activeColor != activeColor;
  }
}

class _WheelPointerPainter extends CustomPainter {
  const _WheelPointerPainter({
    required this.deflection,
    required this.color,
  });

  final double deflection;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, 4);
    canvas.rotate(-deflection);

    final path = Path()
      ..moveTo(-11, 0)
      ..lineTo(11, 0)
      ..lineTo(0, 26)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawCircle(Offset.zero, 5, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WheelPointerPainter oldDelegate) {
    return oldDelegate.deflection != deflection || oldDelegate.color != color;
  }
}

// =============================================================================
// 6. TRIVIA BLITZ (GameId.triviaBlitz) — 10 Questions, 15s Timer, Streaks
// =============================================================================

enum _TriviaPhase { asking, reveal, finished }

class TriviaBlitzScreen extends StatefulWidget {
  const TriviaBlitzScreen({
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
  State<TriviaBlitzScreen> createState() => _TriviaBlitzScreenState();
}

class _TriviaBlitzScreenState extends State<TriviaBlitzScreen> {
  static const int _totalQuestions = 10;
  static const double _questionSeconds = 15.0;

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<int> _streaks;
  late List<TriviaQuestion> _questions;
  int _qIndex = 0;
  int _activePlayer = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _secondsLeft = _questionSeconds;

  int? _selectedOption;
  int _lastEarned = 0;
  bool _timedOut = false;
  _TriviaPhase _phase = _TriviaPhase.asking;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  Timer? _clockTimer;
  Timer? _tickTimer;
  Timer? _advanceTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _TriviaPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.triviaBlitz);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.triviaBlitz,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 4);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _streaks = List<int>.filled(_playerCount, 0);
    final pool = List<TriviaQuestion>.from(PartyData.triviaQuestions)
      ..shuffle(_rng);
    _questions = pool.take(_totalQuestions).toList();
    _qIndex = 0;
    _activePlayer = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'trivia_${DateTime.now().millisecondsSinceEpoch}';

    _loadQuestion();
  }

  void _restartMatch({bool? nextVsBot, int? nextPlayerCount}) {
    setState(() {
      _difficulty = _nextDifficulty;
      _initMatch(
        nextVsBot: nextVsBot ?? _vsBot,
        nextPlayerCount: nextPlayerCount ?? _playerCount,
      );
    });
  }

  void _loadQuestion() {
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();

    _selectedOption = null;
    _lastEarned = 0;
    _timedOut = false;
    _secondsLeft = _questionSeconds;
    _phase = _TriviaPhase.asking;

    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (!mounted || _phase != _TriviaPhase.asking) {
        t.cancel();
        return;
      }
      setState(() {
        _secondsLeft = (_secondsLeft - 0.1).clamp(0.0, _questionSeconds);
      });
      if (_secondsLeft <= 0.0) {
        t.cancel();
        _handleTimeout();
      }
    });

    if (_vsBot && _activePlayer == 1) {
      final delay = TriviaBlitzBot.thinkDelayFor(_difficulty, _rng);
      _botTimer = Timer(delay, () {
        if (!mounted || _phase != _TriviaPhase.asking) return;
        final q = _questions[_qIndex];
        final pick = TriviaBlitzBot.pickOptionIndex(
          correctIndex: q.correctIndex,
          optionCount: q.options.length,
          difficulty: _difficulty,
          rng: _rng,
        );
        _submitAnswer(pick, fromBot: true);
      });
    }
  }

  void _handleTimeout() {
    if (_phase != _TriviaPhase.asking) return;
    _botTimer?.cancel();
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    setState(() {
      _streaks[_activePlayer] = 0;
      _timedOut = true;
      _lastEarned = 0;
      _moveCount++;
      _phase = _TriviaPhase.reveal;
    });
    _scheduleNextQuestion();
  }

  void _submitAnswer(int index, {bool fromBot = false}) {
    if (_phase != _TriviaPhase.asking) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    _tickTimer?.cancel();
    _botTimer?.cancel();

    final q = _questions[_qIndex];
    final correct = index == q.correctIndex;
    int earned = 0;

    if (correct) {
      final streakBonus = (_streaks[_activePlayer] * 3).clamp(0, 15);
      final speedBonus = (_secondsLeft / 3.0).floor().clamp(0, 5);
      earned = 10 + streakBonus + speedBonus;
      _streaks[_activePlayer]++;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    } else {
      _streaks[_activePlayer] = 0;
      ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    setState(() {
      _selectedOption = index;
      _lastEarned = earned;
      _scores[_activePlayer] += earned;
      _moveCount++;
      _phase = _TriviaPhase.reveal;
    });

    _scheduleNextQuestion();
  }

  void _scheduleNextQuestion() {
    _advanceTimer?.cancel();
    _advanceTimer = Timer(const Duration(milliseconds: 1150), () async {
      if (!mounted) return;
      if (_qIndex + 1 >= _questions.length) {
        final winner = PartyHelpers.computeTopScorer(_scores);
        setState(() {
          _phase = _TriviaPhase.finished;
          _showVictoryOverlay = true;
        });
        final isHigh = await PartyHelpers.finishAndRecord(
          cache: widget.cache,
          gameId: GameId.triviaBlitz,
          sessionId: _sessionId,
          playerCount: _playerCount,
          vsBot: _vsBot,
          difficulty: _difficulty,
          moveCount: _moveCount,
          scores: _scores,
          winnerIndex: winner,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) setState(() => _isNewHighScore = isHigh);
      } else {
        setState(() {
          _qIndex++;
          _activePlayer = (_activePlayer + 1) % _playerCount;
          _loadQuestion();
        });
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _tickTimer?.cancel();
    _advanceTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.triviaBlitz);
    final activeColor =
        ArcadeColors.playerColor(_activePlayer % ArcadeColors.playerColors.length);
    final activeName = PartyHelpers.playerName(
      _activePlayer,
      vsBot: _vsBot,
      difficulty: _difficulty,
      playerNames: _playerNames,
      playerCount: _playerCount,
    );
    final q = _questions[_qIndex];
    final streak = _streaks[_activePlayer];
    final winner = PartyHelpers.computeTopScorer(_scores);

    final String banner;
    if (_phase == _TriviaPhase.finished) {
      banner = 'Match Complete';
    } else if (_phase == _TriviaPhase.reveal) {
      if (_timedOut) {
        banner = "TIME'S UP! Correct: ${q.options[q.correctIndex]}";
      } else if (_lastEarned > 0) {
        banner = '$activeName +$_lastEarned pts!';
      } else {
        banner = 'INCORRECT! Answer: ${q.options[q.correctIndex]}';
      }
    } else if (_vsBot && _activePlayer == 1) {
      banner = '$activeName is answering...';
    } else {
      banner = '$activeName · Question ${_qIndex + 1}/$_totalQuestions';
    }

    return GameShell(
      meta: meta,
      cache: widget.cache,
      onChangeMode: widget.onChangeMode,
      difficulty: _nextDifficulty,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      playerNames: _playerNames,
      vsBot: _vsBot,
      onToggleBot: () => _restartMatch(nextVsBot: !_vsBot),
      onChangePlayerCount: (c) => _restartMatch(nextPlayerCount: c),
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      scoreUnit: ' pts',
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _phase == _TriviaPhase.finished,
      winnerIndex: winner,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      onDismissVictoryOverlay: () => setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      victorySummary: PartyHelpers.buildScoreSummary(
        _scores,
        vsBot: _vsBot,
        difficulty: _difficulty,
        playerNames: _playerNames,
        winnerIndex: winner,
      ),
      statusBanner: _phase == _TriviaPhase.finished ? null : banner,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          child: PartyCardFrame(
            accentColor: activeColor,
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: meta.accentColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: meta.accentColor.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        q.category.toUpperCase(),
                        style: TextStyle(
                          color: meta.accentColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (streak > 0) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: ArcadeColors.amber.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'STREAK $streak',
                              style: const TextStyle(
                                color: ArcadeColors.amber,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          'Q ${_qIndex + 1} / $_totalQuestions',
                          style: const TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                PartyTimerBar(
                  secondsLeft: _secondsLeft,
                  totalSeconds: _questionSeconds,
                  accentColor: activeColor,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgBoard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: activeColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    q.question,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: ArcadeColors.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...List<Widget>.generate(q.options.length, (i) {
                  final isCorrect = i == q.correctIndex;
                  final isSelected = _selectedOption == i;

                  Color bg = ArcadeColors.bgElevated;
                  Color border = ArcadeColors.borderSubtle;
                  Color fg = ArcadeColors.textPrimary;
                  IconData? trailing;

                  if (_phase == _TriviaPhase.reveal) {
                    if (isCorrect) {
                      bg = ArcadeColors.emerald.withValues(alpha: 0.22);
                      border = ArcadeColors.emerald;
                      fg = ArcadeColors.emerald;
                      trailing = Icons.check_circle_rounded;
                    } else if (isSelected) {
                      bg = ArcadeColors.coral.withValues(alpha: 0.22);
                      border = ArcadeColors.coral;
                      fg = ArcadeColors.coral;
                      trailing = Icons.cancel_rounded;
                    }
                  }

                  return Padding(
                    padding:
                        EdgeInsets.only(bottom: i < q.options.length - 1 ? 10 : 0),
                    child: Material(
                      color: bg,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _phase == _TriviaPhase.asking
                            ? () => _submitAnswer(i)
                            : null,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 13,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: border, width: 1.5),
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: border.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  String.fromCharCode(65 + i),
                                  style: TextStyle(
                                    color: _phase == _TriviaPhase.reveal
                                        ? fg
                                        : activeColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  q.options[i],
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (trailing != null)
                                Icon(trailing, color: fg, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
