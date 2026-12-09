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
import 'party_data.dart';
import 'party_shared.dart';

// =============================================================================
// 1. CHARADES ACT (GameId.charades)
// =============================================================================

enum _CharadesPhase { ready, active, botSim, finished }

class CharadesScreen extends StatefulWidget {
  const CharadesScreen({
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
  State<CharadesScreen> createState() => _CharadesScreenState();
}

class _CharadesScreenState extends State<CharadesScreen> {
  static const int _roundSeconds = 45;
  static const List<String> _categories = <String>[
    'All',
    'Animals',
    'Actions',
    'Objects',
    'Food',
    'Characters',
    'Places',
  ];

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<PartyPrompt> _deck;
  int _deckIndex = 0;
  String _selectedCategory = 'All';

  int _activePlayer = 0;
  int _turnIndex = 0;
  int _totalTurns = 4;
  int _turnScore = 0;
  int _turnPassed = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _timeLeft = _roundSeconds.toDouble();

  _CharadesPhase _phase = _CharadesPhase.ready;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  final List<String> _botFeed = <String>[];

  Timer? _clockTimer;
  Timer? _turnTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _CharadesPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.charades);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _turnTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.charades,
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
    _turnIndex = 0;
    _totalTurns = _playerCount == 2 ? 4 : _playerCount;
    _turnScore = 0;
    _turnPassed = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _timeLeft = _roundSeconds.toDouble();
    _phase = _CharadesPhase.ready;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _botFeed.clear();
    _sessionId = 'charades_${DateTime.now().millisecondsSinceEpoch}';
    _rebuildDeck();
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

  void _rebuildDeck() {
    final filtered = _selectedCategory == 'All'
        ? List<PartyPrompt>.from(PartyData.charadesPrompts)
        : PartyData.charadesPrompts
            .where((p) => p.category == _selectedCategory)
            .toList();
    filtered.shuffle(_rng);
    _deck = filtered;
    _deckIndex = 0;
  }

  PartyPrompt get _currentPrompt {
    if (_deck.isEmpty) _rebuildDeck();
    if (_deckIndex >= _deck.length) {
      _deck.shuffle(_rng);
      _deckIndex = 0;
    }
    return _deck[_deckIndex];
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _turnTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _startPlayerTurn() {
    if (_vsBot && _activePlayer == 1) {
      _startBotTurn();
      return;
    }
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      _phase = _CharadesPhase.active;
      _turnScore = 0;
      _turnPassed = 0;
      _timeLeft = _roundSeconds.toDouble();
    });

    _turnTimer?.cancel();
    int lastWhole = _roundSeconds;
    _turnTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _phase != _CharadesPhase.active) {
        timer.cancel();
        return;
      }
      setState(() {
        _timeLeft = math.max(0, _timeLeft - 0.1);
      });
      final ceilSec = _timeLeft.ceil();
      if (ceilSec != lastWhole && ceilSec <= 5 && ceilSec > 0) {
        lastWhole = ceilSec;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
      if (_timeLeft <= 0) {
        timer.cancel();
        _finishTurn();
      }
    });
  }

  void _startBotTurn() {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    setState(() {
      _phase = _CharadesPhase.botSim;
      _turnScore = 0;
      _turnPassed = 0;
      _timeLeft = 8.0;
      _botFeed.clear();
    });

    final int targetActions = switch (_difficulty) {
      BotDifficulty.easy => 4 + _rng.nextInt(2),
      BotDifficulty.hard => 7 + _rng.nextInt(2),
      BotDifficulty.superHard => 10 + _rng.nextInt(3),
    };
    final double successProb = switch (_difficulty) {
      BotDifficulty.easy => 0.65,
      BotDifficulty.hard => 0.84,
      BotDifficulty.superHard => 0.94,
    };

    int step = 0;
    _turnTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _phase != _CharadesPhase.botSim) {
        timer.cancel();
        return;
      }
      setState(() {
        _timeLeft = math.max(0, _timeLeft - 0.1);
      });
      if (_timeLeft <= 0) {
        timer.cancel();
        _finishTurn();
      }
    });

    final intervalMs = (7200 / targetActions).round().clamp(450, 1800);
    _botTimer = Timer.periodic(Duration(milliseconds: intervalMs), (timer) {
      if (!mounted || _phase != _CharadesPhase.botSim) {
        timer.cancel();
        return;
      }
      step++;
      if (step > targetActions) {
        timer.cancel();
        return;
      }
      final prompt = _currentPrompt;
      final hit = _rng.nextDouble() < successProb;
      setState(() {
        _deckIndex++;
        _moveCount++;
        if (hit) {
          _scores[_activePlayer]++;
          _turnScore++;
          _botFeed.insert(0, '✓ ${prompt.word}');
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        } else {
          _turnPassed++;
          _botFeed.insert(0, '→ Passed ${prompt.word}');
          ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
        }
        if (_botFeed.length > 5) _botFeed.removeLast();
      });
    });
  }

  void _handleGotIt() {
    if (_phase != _CharadesPhase.active) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _scores[_activePlayer]++;
      _turnScore++;
      _moveCount++;
      _deckIndex++;
    });
  }

  void _handlePass() {
    if (_phase != _CharadesPhase.active) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _turnPassed++;
      _moveCount++;
      _deckIndex++;
    });
  }

  Future<void> _finishTurn() async {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    _turnIndex++;
    if (_turnIndex >= _totalTurns) {
      final winner = PartyHelpers.computeTopScorer(_scores);
      setState(() {
        _phase = _CharadesPhase.finished;
        _showVictoryOverlay = true;
      });
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.charades,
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
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {
        _activePlayer = (_activePlayer + 1) % _playerCount;
        _phase = _CharadesPhase.ready;
        _timeLeft = _roundSeconds.toDouble();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.charades);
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
      isFinished: _phase == _CharadesPhase.finished,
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
      statusBanner: _phase == _CharadesPhase.finished
          ? null
          : 'Round ${(_turnIndex ~/ _playerCount) + 1} · $activeName acting',
      extraControl: _phase == _CharadesPhase.ready
          ? PopupMenuButton<String>(
              initialValue: _selectedCategory,
              onSelected: (cat) {
                setState(() {
                  _selectedCategory = cat;
                  _rebuildDeck();
                });
              },
              itemBuilder: (_) => _categories
                  .map(
                    (c) => PopupMenuItem<String>(
                      value: c,
                      child: Text(c),
                    ),
                  )
                  .toList(),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: ArcadeColors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                      color: ArcadeColors.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(Icons.category_rounded,
                        size: 14, color: ArcadeColors.amber),
                    const SizedBox(width: 5),
                    Text(
                      _selectedCategory,
                      style: const TextStyle(
                        color: ArcadeColors.amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PartyExtendedScoreStrip(
              playerCount: _playerCount,
              activePlayer: _activePlayer,
              scores: _scores,
              playerNames: _playerNames,
              vsBot: _vsBot,
              difficulty: _difficulty,
            ),
            if (_playerCount > 4) const SizedBox(height: 10),
            if (_phase == _CharadesPhase.ready)
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      _vsBot && _activePlayer == 1
                          ? Icons.smart_toy_rounded
                          : Icons.theater_comedy_rounded,
                      size: 54,
                      color: activeColor,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      "${activeName.toUpperCase()}'S TURN",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _vsBot && _activePlayer == 1
                          ? 'Bot (${_difficulty.label}) is ready for its rapid-fire acting round!'
                          : 'Hold the screen facing teammates without peeking.\nAct out clues for 45 seconds!',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ArcadeButton(
                        label: _vsBot && _activePlayer == 1
                            ? 'RUN BOT ROUND'
                            : 'START 45s ROUND',
                        icon: Icons.play_arrow_rounded,
                        color: activeColor,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _startPlayerTurn,
                      ),
                    ),
                  ],
                ),
              )
            else if (_phase == _CharadesPhase.botSim)
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PartyTimerBar(
                      secondsLeft: _timeLeft,
                      totalSeconds: 8.0,
                      accentColor: activeColor,
                      label: 'BOT ACTING BLITZ',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Bot scored $_turnScore pts',
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._botFeed.map(
                      (line) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          line,
                          style: TextStyle(
                            color: line.startsWith('✓')
                                ? ArcadeColors.emerald
                                : ArcadeColors.textMuted,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PartyTimerBar(
                      secondsLeft: _timeLeft,
                      totalSeconds: _roundSeconds.toDouble(),
                      accentColor: activeColor,
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: activeColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: activeColor.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        _currentPrompt.category.toUpperCase(),
                        style: TextStyle(
                          color: activeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _currentPrompt.word.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'This turn: +$_turnScore · Passed: $_turnPassed',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ArcadeButton(
                            label: 'PASS',
                            icon: Icons.skip_next_rounded,
                            color: ArcadeColors.amber,
                            outlined: true,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: _phase == _CharadesPhase.active
                                ? _handlePass
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ArcadeButton(
                            label: 'GOT IT (+1)',
                            icon: Icons.check_circle_rounded,
                            color: ArcadeColors.emerald,
                            hapticsEnabled: widget.cache.hapticsEnabled,
                            onPressed: _phase == _CharadesPhase.active
                                ? _handleGotIt
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 2. QUICK DRAW (GameId.quickDraw)
// =============================================================================

class _DrawStroke {
  _DrawStroke({
    required this.points,
    required this.color,
    required this.width,
  });

  final List<Offset> points;
  final Color color;
  final double width;
}

enum _DrawPhase { curtain, drawing, botDrawing, finished }

class QuickDrawScreen extends StatefulWidget {
  const QuickDrawScreen({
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
  State<QuickDrawScreen> createState() => _QuickDrawScreenState();
}

class _QuickDrawScreenState extends State<QuickDrawScreen> {
  static const int _roundSeconds = 45;
  static const List<Color> _palette = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
  ];
  static const List<double> _brushSizes = <double>[3.5, 7.0, 12.0];

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<PartyPrompt> _deck;
  int _deckIndex = 0;

  int _activePlayer = 0;
  int _turnIndex = 0;
  int _totalTurns = 4;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _timeLeft = _roundSeconds.toDouble();

  final List<_DrawStroke> _strokes = <_DrawStroke>[];
  _DrawStroke? _activeStroke;
  Color _selectedColor = ArcadeColors.cyan;
  double _selectedWidth = 7.0;
  bool _wordVisible = true;

  _DrawPhase _phase = _DrawPhase.curtain;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  // Bot guessing on P1's drawing & Bot's own drawing prompt
  String _botGuessBanner = '';
  List<String> _botChoices = const <String>[];
  int _botDoodleStep = 0;

  Timer? _clockTimer;
  Timer? _turnTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _DrawPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.quickDraw);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _turnTimer?.cancel();
    _botTimer?.cancel();

    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.quickDraw,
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
    _deck = List<PartyPrompt>.from(PartyData.charadesPrompts)..shuffle(_rng);
    _deckIndex = 0;
    _activePlayer = 0;
    _turnIndex = 0;
    _totalTurns = _playerCount == 2 ? 4 : _playerCount;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _timeLeft = _roundSeconds.toDouble();
    _strokes.clear();
    _activeStroke = null;
    _selectedColor = ArcadeColors.cyan;
    _selectedWidth = 7.0;
    _wordVisible = true;
    _botGuessBanner = '';
    _phase = _DrawPhase.curtain;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'qdraw_${DateTime.now().millisecondsSinceEpoch}';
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

  PartyPrompt get _currentPrompt {
    if (_deckIndex >= _deck.length) {
      _deck.shuffle(_rng);
      _deckIndex = 0;
    }
    return _deck[_deckIndex];
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _turnTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _revealAndStartDrawing() {
    if (_vsBot && _activePlayer == 1) {
      _startBotSketchTurn();
      return;
    }
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _phase = _DrawPhase.drawing;
      _strokes.clear();
      _activeStroke = null;
      _wordVisible = true;
      _botGuessBanner = '';
      _timeLeft = _roundSeconds.toDouble();
    });
    _startRoundTimer();
  }

  void _startRoundTimer() {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    int lastSec = _roundSeconds;
    _turnTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted ||
          (_phase != _DrawPhase.drawing && _phase != _DrawPhase.botDrawing)) {
        timer.cancel();
        return;
      }
      setState(() {
        _timeLeft = math.max(0, _timeLeft - 0.1);
      });
      final ceilSec = _timeLeft.ceil();
      if (ceilSec != lastSec && ceilSec <= 5 && ceilSec > 0) {
        lastSec = ceilSec;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
      if (_timeLeft <= 0) {
        timer.cancel();
        _advanceTurn();
      }
    });

    if (_vsBot && _phase == _DrawPhase.drawing) {
      final int guessIntervalMs = switch (_difficulty) {
        BotDifficulty.easy => 3800,
        BotDifficulty.hard => 2600,
        BotDifficulty.superHard => 1900,
      };
      _botTimer = Timer.periodic(Duration(milliseconds: guessIntervalMs), (t) {
        if (!mounted || _phase != _DrawPhase.drawing) {
          t.cancel();
          return;
        }
        final totalPoints = _strokes.fold<int>(0, (s, st) => s + st.points.length);
        if (totalPoints < 12) {
          setState(() => _botGuessBanner = 'Bot: "Keep drawing..."');
          return;
        }
        final double matchChance = switch (_difficulty) {
          BotDifficulty.easy => 0.28,
          BotDifficulty.hard => 0.48,
          BotDifficulty.superHard => 0.68,
        };
        if (_rng.nextDouble() < matchChance) {
          final guessed = _currentPrompt.word;
          setState(() {
            _botGuessBanner = 'Bot guessed "$guessed"! (+1)';
            _scores[_activePlayer]++;
            _moveCount++;
            _deckIndex++;
            _strokes.clear();
          });
          ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        } else {
          final decoy = _deck[_rng.nextInt(_deck.length)].word;
          setState(() => _botGuessBanner = 'Bot guesses: "$decoy"?');
        }
      });
    }
  }

  void _startBotSketchTurn() {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    final prompt = _currentPrompt;
    final distractors = PartyData.charadesPrompts
        .where((p) => p.word != prompt.word)
        .toList()
      ..shuffle(_rng);
    _botChoices = <String>[
      prompt.word,
      distractors[0].word,
      distractors[1].word,
      distractors[2].word,
    ]..shuffle(_rng);

    setState(() {
      _phase = _DrawPhase.botDrawing;
      _strokes.clear();
      _botDoodleStep = 0;
      _timeLeft = 20.0;
      _botGuessBanner = 'Guess what Bot is sketching!';
    });

    _startRoundTimer();
    _botTimer = Timer.periodic(const Duration(milliseconds: 550), (t) {
      if (!mounted || _phase != _DrawPhase.botDrawing) {
        t.cancel();
        return;
      }
      setState(() {
        _botDoodleStep++;
        _strokes.add(_generateBotDoodleStroke(_botDoodleStep, prompt.word));
      });
    });
  }

  _DrawStroke _generateBotDoodleStroke(int step, String word) {
    final seed = word.codeUnits.fold<int>(0, (a, b) => a + b * 17) + step * 31;
    final r = math.Random(seed);
    final pts = <Offset>[];
    final cx = 90 + r.nextDouble() * 140;
    final cy = 60 + r.nextDouble() * 120;
    final radius = 25 + r.nextDouble() * 55;
    final kind = seed % 3;
    if (kind == 0) {
      for (int i = 0; i <= 16; i++) {
        final a = (i / 16) * math.pi * 2;
        pts.add(Offset(cx + math.cos(a) * radius, cy + math.sin(a) * radius));
      }
    } else if (kind == 1) {
      pts.add(Offset(cx - radius, cy + radius * 0.4));
      pts.add(Offset(cx, cy - radius));
      pts.add(Offset(cx + radius, cy + radius * 0.4));
      pts.add(Offset(cx - radius, cy + radius * 0.4));
    } else {
      for (int i = 0; i < 6; i++) {
        pts.add(Offset(
          40 + r.nextDouble() * 220,
          30 + r.nextDouble() * 180,
        ));
      }
    }
    return _DrawStroke(
      points: pts,
      color: _palette[step % _palette.length],
      width: 6.0,
    );
  }

  void _handleBotChoiceGuess(String choice) {
    if (_phase != _DrawPhase.botDrawing) return;
    final correct = choice == _currentPrompt.word;
    _moveCount++;
    if (correct) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      // Both Bot (drawer) and P1 (guesser) or drawer get point; reward P1 for guessing fast & Bot for clarity
      setState(() {
        _scores[0]++;
        _scores[1]++;
        _deckIndex++;
      });
      _startBotSketchTurn();
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _botGuessBanner = 'Not "$choice" — keep watching!';
      });
    }
  }

  void _handleGotIt() {
    if (_phase != _DrawPhase.drawing) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _scores[_activePlayer]++;
      _moveCount++;
      _deckIndex++;
      _strokes.clear();
      _activeStroke = null;
      _botGuessBanner = '';
    });
  }

  void _handleSkip() {
    if (_phase != _DrawPhase.drawing) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _moveCount++;
      _deckIndex++;
      _strokes.clear();
      _activeStroke = null;
      _botGuessBanner = '';
    });
  }

  Future<void> _advanceTurn() async {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    _turnIndex++;
    if (_turnIndex >= _totalTurns) {
      final winner = PartyHelpers.computeTopScorer(_scores);
      setState(() {
        _phase = _DrawPhase.finished;
        _showVictoryOverlay = true;
      });
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.quickDraw,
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
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {
        _activePlayer = (_activePlayer + 1) % _playerCount;
        _strokes.clear();
        _activeStroke = null;
        _phase = _DrawPhase.curtain;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.quickDraw);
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
      isFinished: _phase == _DrawPhase.finished,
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
      statusBanner: _phase == _DrawPhase.finished
          ? null
          : '$activeName is sketching',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PartyExtendedScoreStrip(
              playerCount: _playerCount,
              activePlayer: _activePlayer,
              scores: _scores,
              playerNames: _playerNames,
              vsBot: _vsBot,
              difficulty: _difficulty,
            ),
            if (_playerCount > 4) const SizedBox(height: 8),
            if (_phase == _DrawPhase.curtain)
              _vsBot && _activePlayer == 1
                  ? PartyCardFrame(
                      accentColor: activeColor,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.smart_toy_rounded,
                              size: 52, color: activeColor),
                          const SizedBox(height: 12),
                          Text(
                            'BOT SKETCH ROUND',
                            style: TextStyle(
                              color: activeColor,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Watch Bot draw on the neon canvas and pick the matching word before time expires!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: ArcadeColors.textSecondary),
                          ),
                          const SizedBox(height: 18),
                          ArcadeButton(
                            label: 'START BOT SKETCH',
                            icon: Icons.brush_rounded,
                            color: activeColor,
                            onPressed: _revealAndStartDrawing,
                          ),
                        ],
                      ),
                    )
                  : PassDeviceCurtain(
                      playerName: activeName,
                      playerColor: activeColor,
                      prompt:
                          'Tap to peek at your secret drawing prompt, then sketch while others guess!',
                      buttonLabel: 'REVEAL SECRET WORD',
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onReveal: _revealAndStartDrawing,
                    )
            else if (_phase == _DrawPhase.botDrawing)
              _buildBotDrawingView(activeColor)
            else
              _buildCanvasView(activeColor),
          ],
        ),
      ),
    );
  }

  Widget _buildBotDrawingView(Color activeColor) {
    return PartyCardFrame(
      accentColor: activeColor,
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PartyTimerBar(
            secondsLeft: _timeLeft,
            totalSeconds: 20.0,
            accentColor: activeColor,
            label: _botGuessBanner,
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 1.35,
            child: Container(
              decoration: BoxDecoration(
                color: ArcadeColors.bgBoard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ArcadeColors.borderSubtle),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: CustomPaint(
                  painter: _NeonCanvasPainter(
                    strokes: _strokes,
                    activeStroke: null,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 3.1,
            children: _botChoices.map((c) {
              return ArcadeButton(
                label: c,
                color: ArcadeColors.cyan,
                outlined: true,
                compact: true,
                onPressed: () => _handleBotChoiceGuess(c),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvasView(Color activeColor) {
    final prompt = _currentPrompt;
    return PartyCardFrame(
      accentColor: activeColor,
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PartyTimerBar(
            secondsLeft: _timeLeft,
            totalSeconds: _roundSeconds.toDouble(),
            accentColor: activeColor,
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: activeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: activeColor.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _wordVisible
                              ? '${prompt.category}: ${prompt.word.toUpperCase()}'
                              : 'WORD HIDDEN — SKETCH!',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: activeColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () =>
                            setState(() => _wordVisible = !_wordVisible),
                        child: Icon(
                          _wordVisible
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                          size: 18,
                          color: activeColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_botGuessBanner.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _botGuessBanner,
              style: const TextStyle(
                color: ArcadeColors.amber,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 1.35,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onPanStart: (details) {
                    setState(() {
                      _activeStroke = _DrawStroke(
                        points: <Offset>[details.localPosition],
                        color: _selectedColor,
                        width: _selectedWidth,
                      );
                    });
                  },
                  onPanUpdate: (details) {
                    final pos = Offset(
                      details.localPosition.dx.clamp(0.0, constraints.maxWidth),
                      details.localPosition.dy
                          .clamp(0.0, constraints.maxHeight),
                    );
                    setState(() {
                      _activeStroke?.points.add(pos);
                    });
                  },
                  onPanEnd: (_) {
                    if (_activeStroke != null) {
                      setState(() {
                        _strokes.add(_activeStroke!);
                        _activeStroke = null;
                      });
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgBoard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: ArcadeColors.borderSubtle),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CustomPaint(
                        painter: _NeonCanvasPainter(
                          strokes: _strokes,
                          activeStroke: _activeStroke,
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          // Brush controls: 5 neon colors + 3 sizes + Undo + Clear
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                ..._palette.map((c) {
                  final sel = _selectedColor == c;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedColor = c),
                    child: Container(
                      width: 26,
                      height: 26,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c,
                        border: Border.all(
                          color: sel ? Colors.white : Colors.transparent,
                          width: 2.4,
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(width: 6),
                ..._brushSizes.map((w) {
                  final sel = _selectedWidth == w;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedWidth = w),
                    child: Container(
                      width: 28,
                      height: 28,
                      margin: const EdgeInsets.only(right: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel
                            ? ArcadeColors.textPrimary.withValues(alpha: 0.16)
                            : ArcadeColors.bgElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: sel
                              ? ArcadeColors.textPrimary
                              : ArcadeColors.borderSubtle,
                        ),
                      ),
                      child: Container(
                        width: w + 3,
                        height: w + 3,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _selectedColor,
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(width: 6),
                ArcadeIconPill(
                  icon: Icons.undo_rounded,
                  tooltip: 'Undo stroke',
                  enabled: _strokes.isNotEmpty,
                  onTap: () => setState(() => _strokes.removeLast()),
                ),
                const SizedBox(width: 6),
                ArcadeIconPill(
                  icon: Icons.delete_sweep_rounded,
                  tooltip: 'Clear canvas',
                  color: ArcadeColors.coral,
                  enabled: _strokes.isNotEmpty,
                  onTap: () => setState(() => _strokes.clear()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: ArcadeButton(
                  label: 'SKIP',
                  icon: Icons.skip_next_rounded,
                  color: ArcadeColors.amber,
                  outlined: true,
                  compact: true,
                  onPressed: _handleSkip,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ArcadeButton(
                  label: 'GOT IT (+1)',
                  icon: Icons.check_circle_rounded,
                  color: ArcadeColors.emerald,
                  compact: true,
                  onPressed: _handleGotIt,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NeonCanvasPainter extends CustomPainter {
  _NeonCanvasPainter({required this.strokes, required this.activeStroke});

  final List<_DrawStroke> strokes;
  final _DrawStroke? activeStroke;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle blueprint dots
    final dotPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1.5;
    for (double x = 20; x < size.width; x += 28) {
      for (double y = 20; y < size.height; y += 28) {
        canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
      }
    }

    for (final s in strokes) {
      _paintStroke(canvas, s);
    }
    if (activeStroke != null) {
      _paintStroke(canvas, activeStroke!);
    }
  }

  void _paintStroke(Canvas canvas, _DrawStroke s) {
    if (s.points.isEmpty) return;
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (s.points.length == 1) {
      canvas.drawCircle(
        s.points.first,
        s.width * 0.5,
        Paint()..color = s.color,
      );
      return;
    }

    final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
    for (int i = 1; i < s.points.length; i++) {
      path.lineTo(s.points[i].dx, s.points[i].dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _NeonCanvasPainter oldDelegate) => true;
}

// =============================================================================
// 3. FORBIDDEN WORDS / TABOO (GameId.wordGuess)
// =============================================================================

enum _TabooPhase { curtain, active, botSim, finished }

class WordGuessScreen extends StatefulWidget {
  const WordGuessScreen({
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
  State<WordGuessScreen> createState() => _WordGuessScreenState();
}

class _WordGuessScreenState extends State<WordGuessScreen> {
  static const int _roundSeconds = 45;
  final math.Random _rng = math.Random();

  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<TabooCard> _deck;
  int _deckIndex = 0;

  int _activePlayer = 0;
  int _turnIndex = 0;
  int _totalTurns = 4;
  int _turnScore = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  double _timeLeft = _roundSeconds.toDouble();

  _TabooPhase _phase = _TabooPhase.curtain;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  final List<String> _botFeed = <String>[];

  Timer? _clockTimer;
  Timer? _turnTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _TabooPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.wordGuess);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.wordGuess,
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
    _deck = List<TabooCard>.from(PartyData.tabooCards)..shuffle(_rng);
    _deckIndex = 0;
    _activePlayer = 0;
    _turnIndex = 0;
    _totalTurns = _playerCount == 2 ? 4 : _playerCount;
    _turnScore = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _timeLeft = _roundSeconds.toDouble();
    _phase = _TabooPhase.curtain;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _botFeed.clear();
    _sessionId = 'taboo_${DateTime.now().millisecondsSinceEpoch}';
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

  TabooCard get _currentCard {
    if (_deckIndex >= _deck.length) {
      _deck.shuffle(_rng);
      _deckIndex = 0;
    }
    return _deck[_deckIndex];
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _turnTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _startTurn() {
    if (_vsBot && _activePlayer == 1) {
      _startBotTurn();
      return;
    }
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _phase = _TabooPhase.active;
      _turnScore = 0;
      _timeLeft = _roundSeconds.toDouble();
    });
    _turnTimer?.cancel();
    int lastSec = _roundSeconds;
    _turnTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _phase != _TabooPhase.active) {
        timer.cancel();
        return;
      }
      setState(() {
        _timeLeft = math.max(0, _timeLeft - 0.1);
      });
      final ceilSec = _timeLeft.ceil();
      if (ceilSec != lastSec && ceilSec <= 5 && ceilSec > 0) {
        lastSec = ceilSec;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.tick);
      }
      if (_timeLeft <= 0) {
        timer.cancel();
        _finishTurn();
      }
    });
  }

  void _startBotTurn() {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    setState(() {
      _phase = _TabooPhase.botSim;
      _turnScore = 0;
      _timeLeft = 7.5;
      _botFeed.clear();
    });
    final int cards = switch (_difficulty) {
      BotDifficulty.easy => 5,
      BotDifficulty.hard => 7,
      BotDifficulty.superHard => 9,
    };
    final double slipRate = switch (_difficulty) {
      BotDifficulty.easy => 0.30,
      BotDifficulty.hard => 0.14,
      BotDifficulty.superHard => 0.04,
    };

    _turnTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _phase != _TabooPhase.botSim) {
        timer.cancel();
        return;
      }
      setState(() => _timeLeft = math.max(0, _timeLeft - 0.1));
      if (_timeLeft <= 0) {
        timer.cancel();
        _finishTurn();
      }
    });

    int count = 0;
    _botTimer = Timer.periodic(
      Duration(milliseconds: (6800 / cards).round()),
      (timer) {
        if (!mounted || _phase != _TabooPhase.botSim) {
          timer.cancel();
          return;
        }
        count++;
        if (count > cards) {
          timer.cancel();
          return;
        }
        final card = _currentCard;
        final slip = _rng.nextDouble() < slipRate;
        setState(() {
          _deckIndex++;
          _moveCount++;
          if (slip) {
            _scores[_activePlayer]--;
            _turnScore--;
            _botFeed.insert(0, '✗ Taboo slip on ${card.word} (-1)');
            ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
          } else {
            _scores[_activePlayer]++;
            _turnScore++;
            _botFeed.insert(0, '✓ Explained ${card.word} (+1)');
            ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
          }
          if (_botFeed.length > 5) _botFeed.removeLast();
        });
      },
    );
  }

  void _handleCorrect() {
    if (_phase != _TabooPhase.active) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _scores[_activePlayer]++;
      _turnScore++;
      _moveCount++;
      _deckIndex++;
    });
  }

  void _handleTabooSlip() {
    if (_phase != _TabooPhase.active) return;
    ArcadeHaptics.heavy(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    setState(() {
      _scores[_activePlayer]--;
      _turnScore--;
      _moveCount++;
      _deckIndex++;
    });
  }

  void _handleSkip() {
    if (_phase != _TabooPhase.active) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    setState(() {
      _moveCount++;
      _deckIndex++;
    });
  }

  Future<void> _finishTurn() async {
    _turnTimer?.cancel();
    _botTimer?.cancel();
    _turnIndex++;
    if (_turnIndex >= _totalTurns) {
      final winner = PartyHelpers.computeTopScorer(_scores);
      setState(() {
        _phase = _TabooPhase.finished;
        _showVictoryOverlay = true;
      });
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.wordGuess,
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
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {
        _activePlayer = (_activePlayer + 1) % _playerCount;
        _phase = _TabooPhase.curtain;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.wordGuess);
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
    final card = _currentCard;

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
      isFinished: _phase == _TabooPhase.finished,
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
      statusBanner: _phase == _TabooPhase.finished
          ? null
          : '$activeName giving Forbidden Word clues',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PartyExtendedScoreStrip(
              playerCount: _playerCount,
              activePlayer: _activePlayer,
              scores: _scores,
              playerNames: _playerNames,
              vsBot: _vsBot,
              difficulty: _difficulty,
            ),
            if (_playerCount > 4) const SizedBox(height: 10),
            if (_phase == _TabooPhase.curtain)
              _vsBot && _activePlayer == 1
                  ? PartyCardFrame(
                      accentColor: activeColor,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.smart_toy_rounded,
                              size: 52, color: activeColor),
                          const SizedBox(height: 12),
                          Text(
                            'BOT TABOO ROUND',
                            style: TextStyle(
                              color: activeColor,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Bot will describe clues rapidly while dodging the 3 banned words!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: ArcadeColors.textSecondary),
                          ),
                          const SizedBox(height: 18),
                          ArcadeButton(
                            label: 'RUN BOT TURN',
                            icon: Icons.play_arrow_rounded,
                            color: activeColor,
                            onPressed: _startTurn,
                          ),
                        ],
                      ),
                    )
                  : PassDeviceCurtain(
                      playerName: activeName,
                      playerColor: activeColor,
                      prompt:
                          'Describe the headline word to your team without speaking any of the 3 taboo words!',
                      buttonLabel: 'START 45s ROUND',
                      hapticsEnabled: widget.cache.hapticsEnabled,
                      onReveal: _startTurn,
                    )
            else if (_phase == _TabooPhase.botSim)
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PartyTimerBar(
                      secondsLeft: _timeLeft,
                      totalSeconds: 7.5,
                      accentColor: activeColor,
                      label: 'BOT CLUE ROUND',
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Turn net: ${_turnScore >= 0 ? '+$_turnScore' : '$_turnScore'} pts',
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._botFeed.map(
                      (line) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(
                          line,
                          style: TextStyle(
                            color: line.startsWith('✓')
                                ? ArcadeColors.emerald
                                : ArcadeColors.coral,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PartyTimerBar(
                      secondsLeft: _timeLeft,
                      totalSeconds: _roundSeconds.toDouble(),
                      accentColor: activeColor,
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 16),
                      decoration: BoxDecoration(
                        color: activeColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: activeColor.withValues(alpha: 0.55)),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          card.word.toUpperCase(),
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'DO NOT SAY:',
                      style: TextStyle(
                        color: ArcadeColors.coral,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...card.forbidden.map(
                      (word) => Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: ArcadeColors.coral.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: ArcadeColors.coral.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const Icon(Icons.block_rounded,
                                size: 16, color: ArcadeColors.coral),
                            const SizedBox(width: 8),
                            Text(
                              word.toUpperCase(),
                              style: const TextStyle(
                                color: ArcadeColors.coral,
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Round net: ${_turnScore >= 0 ? '+$_turnScore' : '$_turnScore'}',
                      style: const TextStyle(
                        color: ArcadeColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ArcadeButton(
                            label: 'SLIP (-1)',
                            icon: Icons.gavel_rounded,
                            color: ArcadeColors.coral,
                            outlined: true,
                            compact: true,
                            onPressed: _handleTabooSlip,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ArcadeButton(
                            label: 'SKIP',
                            color: ArcadeColors.amber,
                            outlined: true,
                            compact: true,
                            onPressed: _handleSkip,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ArcadeButton(
                            label: 'GOT IT (+1)',
                            color: ArcadeColors.emerald,
                            compact: true,
                            onPressed: _handleCorrect,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 4. TRUTH OR DARE (GameId.truthOrDare)
// =============================================================================

enum _TodPhase { spin, choose, card, finished }

class TruthOrDareScreen extends StatefulWidget {
  const TruthOrDareScreen({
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
  State<TruthOrDareScreen> createState() => _TruthOrDareScreenState();
}

class _TruthOrDareScreenState extends State<TruthOrDareScreen>
    with SingleTickerProviderStateMixin {
  static const int _totalRounds = 8;
  final math.Random _rng = math.Random();

  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<int> _scores;
  late List<String> _truthDeck;
  late List<String> _dareDeck;
  int _truthIdx = 0;
  int _dareIdx = 0;

  int _activePlayer = 0;
  int _round = 1;
  int _moveCount = 0;
  int _elapsedSeconds = 0;

  bool _isTruth = true;
  String _currentPrompt = '';
  _TodPhase _phase = _TodPhase.spin;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  late AnimationController _spinController;
  double _currentAngle = 0;
  double _startAngle = 0;
  double _targetAngle = 0;
  bool _isSpinning = false;

  Timer? _clockTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_spinController.value);
        setState(() {
          _currentAngle = _startAngle + (_targetAngle - _startAngle) * t;
        });
      });

    _initMatch();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase == _TodPhase.finished) return;
      _elapsedSeconds++;
    });
    widget.cache.markGameOpened(GameId.truthOrDare);
  }

  void _initMatch({bool? nextVsBot, int? nextPlayerCount}) {
    _botTimer?.cancel();
    _spinController.stop();
    final cfg = PartyMatchConfig.resolve(
      gameId: GameId.truthOrDare,
      cache: widget.cache,
      snapshot: widget.initialSnapshot,
      launchConfig: widget.launchConfig,
    );
    _vsBot = nextVsBot ?? cfg.vsBot;
    _playerCount = _vsBot ? 2 : (nextPlayerCount ?? cfg.playerCount).clamp(2, 8);
    _difficulty = cfg.difficulty;
    _nextDifficulty = _difficulty;
    _playerNames = cfg.playerNames;

    _scores = List<int>.filled(_playerCount, 0);
    _truthDeck = List<String>.from(PartyData.truthPrompts)..shuffle(_rng);
    _dareDeck = List<String>.from(PartyData.darePrompts)..shuffle(_rng);
    _truthIdx = 0;
    _dareIdx = 0;
    _activePlayer = 0;
    _round = 1;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _currentAngle = 0;
    _isSpinning = false;
    _phase = _TodPhase.spin;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sessionId = 'tod_${DateTime.now().millisecondsSinceEpoch}';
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

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _spinController.dispose();
    super.dispose();
  }

  Future<void> _spinSelector() async {
    if (_isSpinning || _phase != _TodPhase.spin) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);

    final picked = _rng.nextInt(_playerCount);
    final segAngle = (2 * math.pi) / _playerCount;
    // Top pointer is at -pi/2; wheel segment i spans [i*seg, (i+1)*seg] before rotation.
    // Center of segment picked is (picked + 0.5)*seg. We want (center + angle) % 2pi == -pi/2 (or 3pi/2).
    final desiredMod = (-math.pi / 2) - (picked + 0.5) * segAngle;
    final extraSpins = (4 + _rng.nextInt(3)) * 2 * math.pi;
    final base = _currentAngle - (_currentAngle % (2 * math.pi));
    _startAngle = _currentAngle;
    _targetAngle = base + extraSpins + desiredMod;

    setState(() => _isSpinning = true);
    await _spinController.forward(from: 0);
    if (!mounted) return;

    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    setState(() {
      _isSpinning = false;
      _activePlayer = picked;
      _phase = _TodPhase.choose;
    });

    if (_vsBot && _activePlayer == 1) {
      _botTimer?.cancel();
      _botTimer = Timer(const Duration(milliseconds: 900), () {
        if (!mounted || _phase != _TodPhase.choose) return;
        _pickTruthOrDare(_rng.nextBool());
      });
    }
  }

  void _pickTruthOrDare(bool isTruth) {
    if (_phase != _TodPhase.choose) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);

    String prompt;
    if (isTruth) {
      if (_truthIdx >= _truthDeck.length) {
        _truthDeck.shuffle(_rng);
        _truthIdx = 0;
      }
      prompt = _truthDeck[_truthIdx++];
    } else {
      if (_dareIdx >= _dareDeck.length) {
        _dareDeck.shuffle(_rng);
        _dareIdx = 0;
      }
      prompt = _dareDeck[_dareIdx++];
    }

    setState(() {
      _isTruth = isTruth;
      _currentPrompt = prompt;
      _phase = _TodPhase.card;
    });

    if (_vsBot && _activePlayer == 1) {
      _botTimer?.cancel();
      _botTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted || _phase != _TodPhase.card) return;
        final double compRate = switch (_difficulty) {
          BotDifficulty.easy => 0.65,
          BotDifficulty.hard => 0.85,
          BotDifficulty.superHard => 0.96,
        };
        _resolveCard(_rng.nextDouble() < compRate);
      });
    }
  }

  Future<void> _resolveCard(bool completed) async {
    if (_phase != _TodPhase.card) return;
    _botTimer?.cancel();
    _moveCount++;
    if (completed) {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      _scores[_activePlayer]++;
    } else {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    if (_round >= _totalRounds) {
      final winner = PartyHelpers.computeTopScorer(_scores);
      setState(() {
        _phase = _TodPhase.finished;
        _showVictoryOverlay = true;
      });
      final isHigh = await PartyHelpers.finishAndRecord(
        cache: widget.cache,
        gameId: GameId.truthOrDare,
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
        _round++;
        _phase = _TodPhase.spin;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.truthOrDare);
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
      isFinished: _phase == _TodPhase.finished,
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
      statusBanner: _phase == _TodPhase.finished
          ? null
          : 'Round $_round / $_totalRounds · ${activeName}',
      onBack: () => Navigator.of(context).pop(),
      onRestart: _restartMatch,
      hapticsEnabled: widget.cache.hapticsEnabled,
      board: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PartyExtendedScoreStrip(
              playerCount: _playerCount,
              activePlayer: _activePlayer,
              scores: _scores,
              playerNames: _playerNames,
              vsBot: _vsBot,
              difficulty: _difficulty,
            ),
            if (_playerCount > 4) const SizedBox(height: 10),
            if (_phase == _TodPhase.spin)
              PartyCardFrame(
                accentColor: meta.accentColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'ROUND $_round OF $_totalRounds',
                      style: TextStyle(
                        color: meta.accentColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 220,
                      height: 220,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          CustomPaint(
                            size: const Size(210, 210),
                            painter: _SelectorWheelPainter(
                              playerCount: _playerCount,
                              angle: _currentAngle,
                              labels: List<String>.generate(
                                _playerCount,
                                (i) => PartyHelpers.playerName(
                                  i,
                                  vsBot: _vsBot,
                                  difficulty: _difficulty,
                                  playerNames: _playerNames,
                                  playerCount: _playerCount,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            child: Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 38,
                              color: ArcadeColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ArcadeButton(
                        label: _isSpinning ? 'SPINNING...' : 'SPIN SELECTOR',
                        icon: Icons.casino_rounded,
                        color: meta.accentColor,
                        onPressed: _isSpinning ? null : _spinSelector,
                      ),
                    ),
                  ],
                ),
              )
            else if (_phase == _TodPhase.choose)
              PartyCardFrame(
                accentColor: activeColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.auto_awesome_rounded,
                        size: 46, color: activeColor),
                    const SizedBox(height: 10),
                    Text(
                      '${activeName.toUpperCase()} CHOSEN!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _vsBot && _activePlayer == 1
                          ? 'Bot is choosing Truth or Dare...'
                          : 'Pick your challenge!',
                      style: const TextStyle(color: ArcadeColors.textSecondary),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ArcadeButton(
                            label: 'TRUTH',
                            icon: Icons.psychology_alt_rounded,
                            color: ArcadeColors.cyan,
                            onPressed: (_vsBot && _activePlayer == 1)
                                ? null
                                : () => _pickTruthOrDare(true),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ArcadeButton(
                            label: 'DARE',
                            icon: Icons.local_fire_department_rounded,
                            color: ArcadeColors.coral,
                            onPressed: (_vsBot && _activePlayer == 1)
                                ? null
                                : () => _pickTruthOrDare(false),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              PartyCardFrame(
                accentColor:
                    _isTruth ? ArcadeColors.cyan : ArcadeColors.coral,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 5),
                      decoration: BoxDecoration(
                        color: (_isTruth
                                ? ArcadeColors.cyan
                                : ArcadeColors.coral)
                            .withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _isTruth
                              ? ArcadeColors.cyan
                              : ArcadeColors.coral,
                        ),
                      ),
                      child: Text(
                        '${activeName.toUpperCase()} · ${_isTruth ? "TRUTH" : "DARE"}',
                        style: TextStyle(
                          color: _isTruth
                              ? ArcadeColors.cyan
                              : ArcadeColors.coral,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      _currentPrompt,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ArcadeButton(
                            label: 'SKIP',
                            icon: Icons.close_rounded,
                            color: ArcadeColors.textSecondary,
                            outlined: true,
                            onPressed: (_vsBot && _activePlayer == 1)
                                ? null
                                : () => _resolveCard(false),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ArcadeButton(
                            label: 'COMPLETE (+1)',
                            icon: Icons.check_rounded,
                            color: ArcadeColors.emerald,
                            onPressed: (_vsBot && _activePlayer == 1)
                                ? null
                                : () => _resolveCard(true),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SelectorWheelPainter extends CustomPainter {
  _SelectorWheelPainter({
    required this.playerCount,
    required this.angle,
    required this.labels,
  });

  final int playerCount;
  final double angle;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 6;
    final seg = (2 * math.pi) / playerCount;

    for (int i = 0; i < playerCount; i++) {
      final start = angle + i * seg;
      final color =
          ArcadeColors.playerColor(i % ArcadeColors.playerColors.length);
      final paint = Paint()
        ..color = color.withValues(alpha: 0.34)
        ..style = PaintingStyle.fill;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        seg,
        true,
        paint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        seg,
        true,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      final mid = start + seg / 2;
      final tx = center.dx + math.cos(mid) * (radius * 0.62);
      final ty = center.dy + math.sin(mid) * (radius * 0.62);
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i].length > 7
              ? '${labels[i].substring(0, 6)}.'
              : labels[i],
          style: const TextStyle(
            color: ArcadeColors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(tx - tp.width / 2, ty - tp.height / 2));
    }

    canvas.drawCircle(
      center,
      16,
      Paint()..color = ArcadeColors.bgDeep,
    );
    canvas.drawCircle(
      center,
      16,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _SelectorWheelPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.playerCount != playerCount;
}
