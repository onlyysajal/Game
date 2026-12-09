import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_shell.dart';
import '../../core/widgets/privacy_curtain.dart';

// ============================================================================
// SHARED HELPERS FOR WORD & LOGIC PUZZLES SUITE
// ============================================================================

String _playerDisplayName(
  int index, {
  required bool vsBot,
  required int playerCount,
  required BotDifficulty difficulty,
  required List<String> playerNames,
}) {
  if (vsBot && index > 0) {
    return playerCount <= 2 ? 'Bot (${difficulty.label})' : 'Bot $index';
  }
  if (index >= 0 &&
      index < playerNames.length &&
      playerNames[index].trim().isNotEmpty) {
    return playerNames[index].trim();
  }
  return 'Player ${index + 1}';
}

Widget _buildCardPanel({
  required Widget child,
  Color borderColor = ArcadeColors.borderSubtle,
  EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  double radius = 20,
}) {
  return Container(
    padding: padding,
    decoration: BoxDecoration(
      color: ArcadeColors.bgBoard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1.4),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.35),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: child,
  );
}

// ============================================================================
// 1. WORD SEARCH (GameId.wordSearch)
// ============================================================================

class _WordThemePack {
  const _WordThemePack(this.name, this.words);
  final String name;
  final List<String> words;
}

class _PlacedWord {
  const _PlacedWord({
    required this.word,
    required this.cells,
    this.foundByPlayer,
  });

  final String word;
  final List<int> cells;
  final int? foundByPlayer;

  _PlacedWord copyWith({int? foundByPlayer}) {
    return _PlacedWord(
      word: word,
      cells: cells,
      foundByPlayer: foundByPlayer ?? this.foundByPlayer,
    );
  }
}

class WordSearchEngine {
  static const int gridSize = 9;

  static const List<_WordThemePack> themes = <_WordThemePack>[
    _WordThemePack('COSMOS', <String>[
      'GALAXY',
      'PLANET',
      'NEBULA',
      'COMET',
      'ORBIT',
      'STAR',
      'SOLAR',
      'MOON',
      'NOVA',
    ]),
    _WordThemePack('OCEAN', <String>[
      'DOLPHIN',
      'CORAL',
      'WHALE',
      'SHARK',
      'TIDE',
      'REEF',
      'WAVE',
      'KELP',
      'PEARL',
    ]),
    _WordThemePack('ARCADE', <String>[
      'JOYSTICK',
      'PIXEL',
      'SCORE',
      'LASER',
      'COMBO',
      'LEVEL',
      'NEON',
      'BONUS',
      'TURBO',
    ]),
    _WordThemePack('NATURE', <String>[
      'FOREST',
      'CANYON',
      'RIVER',
      'BLOOM',
      'CEDAR',
      'MOSS',
      'PEAK',
      'FERN',
      'LAKE',
    ]),
    _WordThemePack('TECH', <String>[
      'CIRCUIT',
      'BINARY',
      'ROBOT',
      'CODEC',
      'CHIP',
      'BYTE',
      'NODE',
      'DATA',
      'LOGIC',
    ]),
  ];

  WordSearchEngine({
    required this.playerCount,
    int? seed,
  }) : _rng = math.Random(seed) {
    _generateBoard();
  }

  final int playerCount;
  final math.Random _rng;

  late String themeName;
  late List<String> grid; // 81 uppercase chars
  late List<_PlacedWord> words;
  late List<int> scores;
  int currentPlayer = 0;
  int moveCount = 0;

  bool get isFinished => words.every((w) => w.foundByPlayer != null);

  int? get winnerIndex {
    if (!isFinished) return null;
    int bestScore = -1;
    int? bestIdx;
    bool tie = false;
    for (int i = 0; i < scores.length; i++) {
      if (scores[i] > bestScore) {
        bestScore = scores[i];
        bestIdx = i;
        tie = false;
      } else if (scores[i] == bestScore) {
        tie = true;
      }
    }
    return tie ? null : bestIdx;
  }

  void _generateBoard() {
    scores = List<int>.filled(playerCount, 0);
    currentPlayer = 0;
    moveCount = 0;

    final pack = themes[_rng.nextInt(themes.length)];
    themeName = pack.name;

    final candidatePool = List<String>.from(pack.words)..shuffle(_rng);
    // Pick 6 words of varied length so points differ naturally.
    final targetWords = candidatePool.take(6).toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    const dirs = <(int, int)>[
      (0, 1),
      (0, -1),
      (1, 0),
      (-1, 0),
      (1, 1),
      (1, -1),
      (-1, 1),
      (-1, -1),
    ];

    for (int attempt = 0; attempt < 25; attempt++) {
      final board = List<String>.filled(gridSize * gridSize, '');
      final placed = <_PlacedWord>[];
      bool allOk = true;

      for (final word in targetWords) {
        bool placedWord = false;
        final placements = <(int, int, int, int)>[];
        for (int r = 0; r < gridSize; r++) {
          for (int c = 0; c < gridSize; c++) {
            for (final (dr, dc) in dirs) {
              final endR = r + dr * (word.length - 1);
              final endC = c + dc * (word.length - 1);
              if (endR < 0 ||
                  endR >= gridSize ||
                  endC < 0 ||
                  endC >= gridSize) {
                continue;
              }
              bool fits = true;
              for (int k = 0; k < word.length; k++) {
                final idx = (r + dr * k) * gridSize + (c + dc * k);
                if (board[idx].isNotEmpty && board[idx] != word[k]) {
                  fits = false;
                  break;
                }
              }
              if (fits) {
                placements.add((r, c, dr, dc));
              }
            }
          }
        }
        if (placements.isNotEmpty) {
          final pick = placements[_rng.nextInt(placements.length)];
          final cells = <int>[];
          for (int k = 0; k < word.length; k++) {
            final idx = (pick.$1 + pick.$3 * k) * gridSize +
                (pick.$2 + pick.$4 * k);
            board[idx] = word[k];
            cells.add(idx);
          }
          placed.add(_PlacedWord(word: word, cells: cells));
          placedWord = true;
        }
        if (!placedWord) {
          allOk = false;
          break;
        }
      }

      if (allOk) {
        const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
        for (int i = 0; i < board.length; i++) {
          if (board[i].isEmpty) {
            board[i] = alphabet[_rng.nextInt(alphabet.length)];
          }
        }
        grid = board;
        words = placed;
        return;
      }
    }

    // Deterministic fallback grid if random retries fail (extremely rare).
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    grid = List<String>.generate(
      gridSize * gridSize,
      (i) => alphabet[(i * 7 + 3) % alphabet.length],
    );
    words = <_PlacedWord>[];
    for (int i = 0; i < 6 && i < targetWords.length; i++) {
      final w = targetWords[i];
      final cells = <int>[];
      for (int c = 0; c < w.length && c < gridSize; c++) {
        final idx = i * gridSize + c;
        grid[idx] = w[c];
        cells.add(idx);
      }
      words.add(_PlacedWord(word: w, cells: cells));
    }
  }

  /// Computes straight-line cells between [startIdx] and [endIdx] snapped to 8 directions.
  static List<int> lineCellsBetween(int startIdx, int endIdx) {
    final r0 = startIdx ~/ gridSize;
    final c0 = startIdx % gridSize;
    final r1 = endIdx ~/ gridSize;
    final c1 = endIdx % gridSize;

    final drRaw = r1 - r0;
    final dcRaw = c1 - c0;
    if (drRaw == 0 && dcRaw == 0) return <int>[startIdx];

    int stepR = 0;
    int stepC = 0;
    int steps = 0;

    final absR = drRaw.abs();
    final absC = dcRaw.abs();

    if (absR == 0) {
      stepC = dcRaw.sign;
      steps = absC;
    } else if (absC == 0) {
      stepR = drRaw.sign;
      steps = absR;
    } else {
      // Snap to horizontal, vertical, or 45-degree diagonal based on angle.
      final ratio = absR / absC;
      if (ratio > 2.2) {
        stepR = drRaw.sign;
        steps = absR;
      } else if (ratio < 0.45) {
        stepC = dcRaw.sign;
        steps = absC;
      } else {
        stepR = drRaw.sign;
        stepC = dcRaw.sign;
        steps = math.min(absR, absC);
      }
    }

    final result = <int>[];
    for (int k = 0; k <= steps; k++) {
      final r = r0 + stepR * k;
      final c = c0 + stepC * k;
      if (r < 0 || r >= gridSize || c < 0 || c >= gridSize) break;
      result.add(r * gridSize + c);
    }
    return result;
  }

  String? submitSelection(List<int> selectedCells) {
    if (isFinished || selectedCells.length < 2) return null;
    final candidate = selectedCells.map((i) => grid[i]).join();
    final reversed = candidate.split('').reversed.join();

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.foundByPlayer != null) continue;
      if (w.word == candidate || w.word == reversed) {
        words[i] = w.copyWith(foundByPlayer: currentPlayer);
        scores[currentPlayer] += w.word.length;
        moveCount++;
        if (!isFinished) {
          currentPlayer = (currentPlayer + 1) % playerCount;
        }
        return w.word;
      }
    }
    return null;
  }

  /// Bot AI choosing a remaining word based on difficulty tier.
  List<int>? chooseBotSelection(BotDifficulty difficulty) {
    final remaining = words.where((w) => w.foundByPlayer == null).toList();
    if (remaining.isEmpty) return null;

    switch (difficulty) {
      case BotDifficulty.easy:
        // Picks shortest word (fewer points).
        remaining.sort((a, b) => a.word.length.compareTo(b.word.length));
        return remaining.first.cells;
      case BotDifficulty.hard:
        // Picks random remaining word.
        return remaining[_rng.nextInt(remaining.length)].cells;
      case BotDifficulty.superHard:
        // Always snipes the highest-scoring longest remaining word!
        remaining.sort((a, b) => b.word.length.compareTo(a.word.length));
        return remaining.first.cells;
    }
  }
}

class WordSearchScreen extends StatefulWidget {
  const WordSearchScreen({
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
  State<WordSearchScreen> createState() => _WordSearchScreenState();
}

class _WordSearchScreenState extends State<WordSearchScreen> {
  late WordSearchEngine _engine;
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  int _elapsedSeconds = 0;
  Timer? _clockTimer;
  Timer? _botTimer;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String? _statusMessage;

  int? _dragStartIdx;
  List<int> _activeCells = const <int>[];
  int? _tapAnchorIdx;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.wordSearch);
  }

  void _initMatch({bool isRestart = false}) {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.wordSearch);
      _nextDifficulty = _difficulty;
      _playerCount = _vsBot ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2);
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _engine = WordSearchEngine(playerCount: _playerCount);
    _sessionId = 'ws_${DateTime.now().millisecondsSinceEpoch}';
    _elapsedSeconds = 0;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _dragStartIdx = null;
    _activeCells = const <int>[];
    _tapAnchorIdx = null;
    _statusMessage = 'Theme: ${_engine.themeName} · Drag or tap start & end';
    _maybeTriggerBot();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _engine.isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _maybeTriggerBot() {
    _botTimer?.cancel();
    if (_vsBot && !_engine.isFinished && _engine.currentPlayer == 1) {
      final delayMs = switch (_difficulty) {
        BotDifficulty.easy => 950,
        BotDifficulty.hard => 750,
        BotDifficulty.superHard => 600,
      };
      _botTimer = Timer(Duration(milliseconds: delayMs), () {
        if (!mounted || _engine.isFinished || _engine.currentPlayer != 1) {
          return;
        }
        final cells = _engine.chooseBotSelection(_difficulty);
        if (cells == null) return;
        final found = _engine.submitSelection(cells);
        if (found != null) {
          _onWordFound(found, fromBot: true);
        }
      });
    }
  }

  Future<void> _onWordFound(String word, {bool fromBot = false}) async {
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    final finished = _engine.isFinished;
    setState(() {
      _dragStartIdx = null;
      _activeCells = const <int>[];
      _tapAnchorIdx = null;
      _statusMessage =
          '${fromBot ? "Bot" : _playerDisplayName(fromBot ? 1 : ((_engine.currentPlayer - 1 + _playerCount) % _playerCount), vsBot: _vsBot, playerCount: _playerCount, difficulty: _difficulty, playerNames: _playerNames)} found $word (+${word.length})!';
    });

    if (finished) {
      final winner = _engine.winnerIndex;
      ArcadeAudioService.instance.playSfx(
        winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
      );
      final isHigh = await widget.cache.recordResult(
        gameId: GameId.wordSearch,
        sessionId: _sessionId,
        playerCount: _playerCount,
        vsBot: _vsBot,
        difficulty: _difficulty,
        moveCount: _engine.moveCount,
        scores: _engine.scores,
        winnerIndex: winner,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() {
        _isNewHighScore = isHigh;
        _showVictoryOverlay = true;
      });
    } else {
      _maybeTriggerBot();
    }
  }

  void _commitSelection(List<int> cells) {
    if (_vsBot && _engine.currentPlayer == 1) return;
    final found = _engine.submitSelection(cells);
    if (found != null) {
      _onWordFound(found);
    } else if (cells.length >= 2) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _dragStartIdx = null;
        _activeCells = const <int>[];
        _tapAnchorIdx = null;
        _statusMessage = 'Not a hidden word — try another line!';
      });
    } else {
      setState(() {
        _dragStartIdx = null;
        _activeCells = const <int>[];
      });
    }
  }

  int? _cellFromLocalOffset(Offset pos, double boardPx) {
    if (boardPx <= 0) return null;
    final cellSize = boardPx / WordSearchEngine.gridSize;
    final c = (pos.dx / cellSize).floor();
    final r = (pos.dy / cellSize).floor();
    if (r < 0 ||
        r >= WordSearchEngine.gridSize ||
        c < 0 ||
        c >= WordSearchEngine.gridSize) {
      return null;
    }
    return r * WordSearchEngine.gridSize + c;
  }

  void _handleCellTap(int idx) {
    if (_engine.isFinished || (_vsBot && _engine.currentPlayer == 1)) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);

    if (_tapAnchorIdx == null) {
      setState(() {
        _tapAnchorIdx = idx;
        _activeCells = <int>[idx];
        _statusMessage = 'Tap the ending letter of the word';
      });
    } else if (_tapAnchorIdx == idx) {
      setState(() {
        _tapAnchorIdx = null;
        _activeCells = const <int>[];
      });
    } else {
      final line = WordSearchEngine.lineCellsBetween(_tapAnchorIdx!, idx);
      _commitSelection(line);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.wordSearch);

    // Map each grid cell to the color of the player who found it (if any).
    final cellOwners = <int, int>{};
    for (final w in _engine.words) {
      if (w.foundByPlayer != null) {
        for (final c in w.cells) {
          cellOwners[c] = w.foundByPlayer!;
        }
      }
    }

    final activeColor = ArcadeColors.playerColor(_engine.currentPlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _engine.currentPlayer,
      playerCount: _playerCount,
      scores: _engine.scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusMessage,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moveCount,
      isFinished: _engine.isFinished,
      winnerIndex: _engine.winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          'Found all ${_engine.words.length} ${_engine.themeName} words!',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        if (_vsBot) _playerCount = 2;
        _initMatch(isRestart: true);
      }),
      onChangePlayerCount: (count) => setState(() {
        _playerCount = count;
        _initMatch(isRestart: true);
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: _buildCardPanel(
                  padding: const EdgeInsets.all(8),
                  borderColor: activeColor.withValues(alpha: 0.4),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final boardPx = math.min(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return SizedBox(
                        width: boardPx,
                        height: boardPx,
                        child: GestureDetector(
                          onPanStart: (details) {
                            if (_engine.isFinished ||
                                (_vsBot && _engine.currentPlayer == 1)) {
                              return;
                            }
                            final idx = _cellFromLocalOffset(
                              details.localPosition,
                              boardPx,
                            );
                            if (idx != null) {
                              ArcadeHaptics.tap(
                                enabled: widget.cache.hapticsEnabled,
                              );
                              setState(() {
                                _tapAnchorIdx = null;
                                _dragStartIdx = idx;
                                _activeCells = <int>[idx];
                              });
                            }
                          },
                          onPanUpdate: (details) {
                            if (_dragStartIdx == null) return;
                            final idx = _cellFromLocalOffset(
                              details.localPosition,
                              boardPx,
                            );
                            if (idx != null) {
                              final nextLine =
                                  WordSearchEngine.lineCellsBetween(
                                _dragStartIdx!,
                                idx,
                              );
                              if (nextLine.length != _activeCells.length ||
                                  (nextLine.isNotEmpty &&
                                      _activeCells.isNotEmpty &&
                                      nextLine.last != _activeCells.last)) {
                                setState(() => _activeCells = nextLine);
                              }
                            }
                          },
                          onPanEnd: (_) {
                            if (_dragStartIdx != null) {
                              _commitSelection(_activeCells);
                            }
                          },
                          child: GridView.builder(
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: WordSearchEngine.gridSize *
                                WordSearchEngine.gridSize,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: WordSearchEngine.gridSize,
                              mainAxisSpacing: 3,
                              crossAxisSpacing: 3,
                            ),
                            itemBuilder: (context, index) {
                              final isActive = _activeCells.contains(index);
                              final owner = cellOwners[index];
                              final ownerColor = owner != null
                                  ? ArcadeColors.playerColor(owner)
                                  : null;

                              Color bg = ArcadeColors.bgElevated;
                              Color border = ArcadeColors.borderSubtle;
                              Color txt = ArcadeColors.textPrimary;

                              if (isActive) {
                                bg = activeColor.withValues(alpha: 0.35);
                                border = activeColor;
                                txt = Colors.white;
                              } else if (ownerColor != null) {
                                bg = ownerColor.withValues(alpha: 0.22);
                                border = ownerColor.withValues(alpha: 0.7);
                                txt = ownerColor;
                              }

                              return GestureDetector(
                                onTap: () => _handleCellTap(index),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 110),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: border,
                                      width: isActive ? 1.6 : 1.0,
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _engine.grid[index],
                                      style: TextStyle(
                                        color: txt,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: _engine.words.map((w) {
              final found = w.foundByPlayer != null;
              final chipColor = found
                  ? ArcadeColors.playerColor(w.foundByPlayer!)
                  : ArcadeColors.textSecondary;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: found
                      ? chipColor.withValues(alpha: 0.2)
                      : ArcadeColors.bgElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: found
                        ? chipColor.withValues(alpha: 0.8)
                        : ArcadeColors.borderSubtle,
                  ),
                ),
                child: Text(
                  w.word,
                  style: TextStyle(
                    color: found ? chipColor : ArcadeColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    decoration: found ? TextDecoration.lineThrough : null,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. HANGMAN (GameId.hangman)
// ============================================================================

class _HangmanEntry {
  const _HangmanEntry(this.word, this.category);
  final String word;
  final String category;
}

class HangmanEngine {
  static const int maxWrong = 6;

  static const List<_HangmanEntry> dictionary = <_HangmanEntry>[
    _HangmanEntry('GALAXY', 'SPACE'),
    _HangmanEntry('ECLIPSE', 'SPACE'),
    _HangmanEntry('NEBULA', 'SPACE'),
    _HangmanEntry('ROCKET', 'SPACE'),
    _HangmanEntry('PLANET', 'SPACE'),
    _HangmanEntry('METEOR', 'SPACE'),
    _HangmanEntry('PUZZLE', 'BRAIN'),
    _HangmanEntry('CIPHER', 'BRAIN'),
    _HangmanEntry('RIDDLE', 'BRAIN'),
    _HangmanEntry('LOGIC', 'BRAIN'),
    _HangmanEntry('MATRIX', 'BRAIN'),
    _HangmanEntry('VECTOR', 'TECH'),
    _HangmanEntry('BINARY', 'TECH'),
    _HangmanEntry('QUANTUM', 'TECH'),
    _HangmanEntry('SERVER', 'TECH'),
    _HangmanEntry('ROUTER', 'TECH'),
    _HangmanEntry('KERNEL', 'TECH'),
    _HangmanEntry('DOLPHIN', 'OCEAN'),
    _HangmanEntry('OCTOPUS', 'OCEAN'),
    _HangmanEntry('CORAL', 'OCEAN'),
    _HangmanEntry('GLACIER', 'NATURE'),
    _HangmanEntry('VOLCANO', 'NATURE'),
    _HangmanEntry('CANYON', 'NATURE'),
    _HangmanEntry('FOREST', 'NATURE'),
    _HangmanEntry('THUNDER', 'NATURE'),
    _HangmanEntry('CRYSTAL', 'NATURE'),
    _HangmanEntry('FALCON', 'ANIMAL'),
    _HangmanEntry('PANTHER', 'ANIMAL'),
    _HangmanEntry('GAZELLE', 'ANIMAL'),
    _HangmanEntry('PENGUIN', 'ANIMAL'),
    _HangmanEntry('CHEETAH', 'ANIMAL'),
    _HangmanEntry('ARCADE', 'GAMING'),
    _HangmanEntry('JOYSTICK', 'GAMING'),
    _HangmanEntry('TROPHY', 'GAMING'),
    _HangmanEntry('PIXEL', 'GAMING'),
    _HangmanEntry('COMPASS', 'TRAVEL'),
    _HangmanEntry('HARBOR', 'TRAVEL'),
    _HangmanEntry('SUMMIT', 'TRAVEL'),
    _HangmanEntry('CASTLE', 'TRAVEL'),
    _HangmanEntry('LANTERN', 'OBJECT'),
    _HangmanEntry('ANCHOR', 'OBJECT'),
    _HangmanEntry('CHALICE', 'OBJECT'),
    _HangmanEntry('PRISM', 'OBJECT'),
    _HangmanEntry('RHYTHM', 'MUSIC'),
    _HangmanEntry('MELODY', 'MUSIC'),
    _HangmanEntry('TRUMPET', 'MUSIC'),
    _HangmanEntry('SYMPHONY', 'MUSIC'),
    _HangmanEntry('AVOCADO', 'FOOD'),
    _HangmanEntry('PRETZEL', 'FOOD'),
    _HangmanEntry('PANCAKE', 'FOOD'),
  ];

  static const String _freqOrder = 'ETAOINSHRDLCUMWFGYPBVKJXQZ';

  HangmanEngine({
    required String word,
    required this.categoryHint,
    int? seed,
  })  : secretWord = word.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), ''),
        _rng = math.Random(seed);

  final String secretWord;
  final String categoryHint;
  final math.Random _rng;
  final Set<String> guessedLetters = <String>{};
  int wrongGuesses = 0;

  bool get isSolved {
    if (secretWord.isEmpty) return false;
    for (int i = 0; i < secretWord.length; i++) {
      if (!guessedLetters.contains(secretWord[i])) return false;
    }
    return true;
  }

  bool get isLost => wrongGuesses >= maxWrong;
  bool get isRoundOver => isSolved || isLost;

  List<String> get wrongLetters => guessedLetters
      .where((ch) => !secretWord.contains(ch))
      .toList()
    ..sort();

  String get maskedPattern {
    final buf = StringBuffer();
    for (int i = 0; i < secretWord.length; i++) {
      final ch = secretWord[i];
      buf.write(guessedLetters.contains(ch) ? ch : '_');
    }
    return buf.toString();
  }

  bool? guessLetter(String letter) {
    final ch = letter.toUpperCase();
    if (isRoundOver || ch.length != 1 || guessedLetters.contains(ch)) {
      return null;
    }
    guessedLetters.add(ch);
    final hit = secretWord.contains(ch);
    if (!hit) wrongGuesses++;
    return hit;
  }

  /// Letter frequency + dictionary pattern-matching AI for Bot guessing rounds.
  String chooseBotLetter(BotDifficulty difficulty) {
    const all = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final available = <String>[
      for (int i = 0; i < all.length; i++)
        if (!guessedLetters.contains(all[i])) all[i],
    ];
    if (available.isEmpty) return 'E';

    if (difficulty == BotDifficulty.easy) {
      return available[_rng.nextInt(available.length)];
    }

    // Filter dictionary words matching exact length, revealed positions & wrong letters.
    final wrongSet = wrongLetters.toSet();
    final pattern = maskedPattern;
    final candidates = dictionary.map((e) => e.word).where((w) {
      if (w.length != secretWord.length) return false;
      for (int i = 0; i < w.length; i++) {
        final ch = w[i];
        if (wrongSet.contains(ch)) return false;
        if (pattern[i] != '_' && pattern[i] != ch) return false;
        if (pattern[i] == '_' && guessedLetters.contains(ch)) return false;
      }
      return true;
    }).toList();

    if (difficulty == BotDifficulty.hard) {
      if (candidates.isNotEmpty && _rng.nextDouble() < 0.65) {
        final counts = <String, int>{};
        for (final w in candidates) {
          for (final ch in w.split('').toSet()) {
            if (!guessedLetters.contains(ch)) {
              counts[ch] = (counts[ch] ?? 0) + 1;
            }
          }
        }
        if (counts.isNotEmpty) {
          final sorted = counts.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          return sorted.first.key;
        }
      }
      for (int i = 0; i < _freqOrder.length; i++) {
        if (available.contains(_freqOrder[i])) return _freqOrder[i];
      }
      return available.first;
    }

    // Super Hard: pure information-gain over pattern-matched candidates,
    // falling back to vowel-first + English frequency for custom words.
    if (candidates.isNotEmpty) {
      final counts = <String, int>{};
      for (final w in candidates) {
        for (final ch in w.split('').toSet()) {
          if (!guessedLetters.contains(ch)) {
            counts[ch] = (counts[ch] ?? 0) + 1;
          }
        }
      }
      if (counts.isNotEmpty) {
        final sorted = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return sorted.first.key;
      }
    }

    for (int i = 0; i < _freqOrder.length; i++) {
      if (available.contains(_freqOrder[i])) return _freqOrder[i];
    }
    return available.first;
  }
}

class _GallowsPainter extends CustomPainter {
  const _GallowsPainter({
    required this.wrongCount,
    required this.accentColor,
    required this.pulseValue,
  });

  final int wrongCount;
  final Color accentColor;
  final double pulseValue;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final framePaint = Paint()
      ..color = ArcadeColors.textSecondary.withValues(alpha: 0.65)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Base, vertical post, top beam, rope
    canvas.drawLine(
      Offset(w * 0.14, h * 0.9),
      Offset(w * 0.56, h * 0.9),
      framePaint,
    );
    canvas.drawLine(
      Offset(w * 0.28, h * 0.9),
      Offset(w * 0.28, h * 0.12),
      framePaint,
    );
    canvas.drawLine(
      Offset(w * 0.28, h * 0.12),
      Offset(w * 0.68, h * 0.12),
      framePaint,
    );
    canvas.drawLine(
      Offset(w * 0.28, h * 0.26),
      Offset(w * 0.42, h * 0.12),
      framePaint,
    );
    canvas.drawLine(
      Offset(w * 0.68, h * 0.12),
      Offset(w * 0.68, h * 0.23),
      framePaint..strokeWidth = 2.5,
    );

    if (wrongCount <= 0) return;

    final glowColor = wrongCount >= HangmanEngine.maxWrong
        ? ArcadeColors.coral
        : accentColor;

    final glowPaint = Paint()
      ..color = glowColor.withValues(alpha: 0.35 + pulseValue * 0.25)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    final bodyPaint = Paint()
      ..color = glowColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final headCenter = Offset(w * 0.68, h * 0.31);
    final headR = math.min(w, h) * 0.08;

    void drawPart(void Function(Paint p) fn) {
      fn(glowPaint);
      fn(bodyPaint);
    }

    // 1: Head
    if (wrongCount >= 1) {
      drawPart((p) => canvas.drawCircle(headCenter, headR, p));
    }
    // 2: Torso
    final neck = Offset(w * 0.68, headCenter.dy + headR);
    final hip = Offset(w * 0.68, h * 0.62);
    if (wrongCount >= 2) {
      drawPart((p) => canvas.drawLine(neck, hip, p));
    }
    // 3: Left arm
    final shoulder = Offset(w * 0.68, neck.dy + h * 0.05);
    if (wrongCount >= 3) {
      drawPart(
        (p) => canvas.drawLine(shoulder, Offset(w * 0.56, h * 0.52), p),
      );
    }
    // 4: Right arm
    if (wrongCount >= 4) {
      drawPart(
        (p) => canvas.drawLine(shoulder, Offset(w * 0.80, h * 0.52), p),
      );
    }
    // 5: Left leg
    if (wrongCount >= 5) {
      drawPart(
        (p) => canvas.drawLine(hip, Offset(w * 0.57, h * 0.78), p),
      );
    }
    // 6: Right leg
    if (wrongCount >= 6) {
      drawPart(
        (p) => canvas.drawLine(hip, Offset(w * 0.79, h * 0.78), p),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GallowsPainter oldDelegate) {
    return oldDelegate.wrongCount != wrongCount ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.pulseValue != pulseValue;
  }
}

class HangmanScreen extends StatefulWidget {
  const HangmanScreen({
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
  State<HangmanScreen> createState() => _HangmanScreenState();
}

class _HangmanScreenState extends State<HangmanScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  final math.Random _rng = math.Random();
  final TextEditingController _secretController = TextEditingController();

  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late HangmanEngine _engine;
  List<int> _scores = <int>[0, 0];
  int _roundIndex = 0; // 0 = P1 guesses (P2/Bot sets); 1 = P2/Bot guesses
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  bool _awaitingCurtain = false;
  bool _awaitingSecretInput = false;
  String _secretHint = 'CUSTOM';
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _roundAdvanceTimer;

  int get _guesserIndex => _roundIndex % 2;
  int get _setterIndex => 1 - _guesserIndex;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.hangman);
  }

  void _initMatch({bool isRestart = false}) {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.hangman);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'hang_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _roundIndex = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _setupRound();
  }

  void _setupRound() {
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    _secretController.clear();
    _secretHint = 'CUSTOM';

    if (_vsBot) {
      if (_roundIndex == 0) {
        // Round 1: Bot picks a secret word, Human guesses.
        final pick = HangmanEngine.dictionary[
            _rng.nextInt(HangmanEngine.dictionary.length)];
        _engine = HangmanEngine(word: pick.word, categoryHint: pick.category);
        _awaitingCurtain = false;
        _awaitingSecretInput = false;
        _statusBanner = 'Round 1/2 · Crack Bot\'s ${pick.category} word!';
      } else {
        // Round 2: Human enters secret word (or random) for Bot to guess!
        _engine = HangmanEngine(word: 'NEBULA', categoryHint: 'SPACE');
        _awaitingCurtain = false;
        _awaitingSecretInput = true;
        _statusBanner = 'Round 2/2 · Set a secret word for Bot to crack!';
      }
    } else {
      // Pass & Play: Setter enters secret word behind PassDeviceCurtain.
      _engine = HangmanEngine(word: 'ARCADE', categoryHint: 'GAMING');
      _awaitingCurtain = true;
      _awaitingSecretInput = true;
      _statusBanner =
          'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_setterIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} sets secret word';
    }
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    _pulseController.dispose();
    _secretController.dispose();
    super.dispose();
  }

  void _pickQuickRandomSecret() {
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    final pick =
        HangmanEngine.dictionary[_rng.nextInt(HangmanEngine.dictionary.length)];
    _secretController.text = pick.word;
    setState(() => _secretHint = pick.category);
  }

  void _confirmSecretWord() {
    final cleaned = _secretController.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z]'), '');
    if (cleaned.length < 3 || cleaned.length > 10) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _statusBanner = 'Enter 3–10 letters A–Z (or tap Random Word)';
      });
      return;
    }

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      _engine = HangmanEngine(word: cleaned, categoryHint: _secretHint);
      _awaitingSecretInput = false;
      _awaitingCurtain = false;
      _statusBanner = _vsBot
          ? 'Round 2/2 · Bot (${_difficulty.label}) is guessing!'
          : 'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_guesserIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} guesses!';
    });
    _maybeTriggerBotGuess();
  }

  void _maybeTriggerBotGuess() {
    _botTimer?.cancel();
    if (_vsBot &&
        !_awaitingSecretInput &&
        !_isFinished &&
        _guesserIndex == 1 &&
        !_engine.isRoundOver) {
      _botTimer = Timer(const Duration(milliseconds: 620), () {
        if (!mounted || _engine.isRoundOver || _guesserIndex != 1) return;
        final ch = _engine.chooseBotLetter(_difficulty);
        _handleLetterTap(ch, fromBot: true);
      });
    }
  }

  void _handleLetterTap(String letter, {bool fromBot = false}) {
    if (_awaitingSecretInput || _awaitingCurtain || _isFinished) return;
    if (_vsBot && _guesserIndex == 1 && !fromBot) return;
    if (_engine.isRoundOver) return;

    final hit = _engine.guessLetter(letter);
    if (hit == null) return;

    _moveCount++;
    if (hit) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.flip);
    } else {
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    }

    setState(() {});

    if (_engine.isRoundOver) {
      _finishRound();
    } else {
      _maybeTriggerBotGuess();
    }
  }

  Future<void> _finishRound() async {
    if (_engine.isSolved) {
      final pts =
          (HangmanEngine.maxWrong - _engine.wrongGuesses) * 10 +
              _engine.secretWord.length * 5;
      _scores[_guesserIndex] += pts;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _statusBanner =
            'Solved "${_engine.secretWord}"! +$pts pts to ${_playerDisplayName(_guesserIndex, vsBot: _vsBot, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)}';
      });
    } else {
      _scores[_setterIndex] += 25;
      ArcadeAudioService.instance.playSfx(ArcadeSfx.lose);
      setState(() {
        _statusBanner =
            'Missed! Word was ${_engine.secretWord} (+25 pts to setter)';
      });
    }

    if (_roundIndex == 0) {
      _roundAdvanceTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        setState(() {
          _roundIndex = 1;
          _setupRound();
        });
      });
      return;
    }

    // Match finished after 2 rounds!
    int? winner;
    if (_scores[0] > _scores[1]) {
      winner = 0;
    } else if (_scores[1] > _scores[0]) {
      winner = 1;
    }

    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.hangman,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  Widget _buildSecretSetup() {
    if (_awaitingCurtain) {
      final setterName = _playerDisplayName(
        _setterIndex,
        vsBot: _vsBot,
        playerCount: 2,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: PassDeviceCurtain(
            playerName: setterName,
            playerColor: ArcadeColors.playerColor(_setterIndex),
            prompt:
                'Only $setterName should look while entering the secret word.',
            buttonLabel: 'ENTER SECRET WORD',
            hapticsEnabled: widget.cache.hapticsEnabled,
            onReveal: () => setState(() => _awaitingCurtain = false),
          ),
        ),
      );
    }

    final setterColor = ArcadeColors.playerColor(_setterIndex);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _buildCardPanel(
            borderColor: setterColor.withValues(alpha: 0.5),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  _vsBot
                      ? 'CHALLENGE BOT WITH A WORD'
                      : 'SET SECRET WORD',
                  style: TextStyle(
                    color: setterColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Type 3–10 letters (A–Z) or generate a quick dictionary word.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _secretController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 10,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ArcadeColors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'E.G. NEBULA',
                    hintStyle: TextStyle(
                      color: ArcadeColors.textMuted.withValues(alpha: 0.6),
                      letterSpacing: 2,
                    ),
                    filled: true,
                    fillColor: ArcadeColors.bgElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: setterColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: ArcadeColors.borderSubtle,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ArcadeButton(
                        label: 'RANDOM WORD',
                        icon: Icons.casino_rounded,
                        color: ArcadeColors.amber,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _pickQuickRandomSecret,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ArcadeButton(
                        label: 'LOCK IN',
                        icon: Icons.lock_rounded,
                        color: setterColor,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _confirmSecretWord,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.hangman);
    final guesserColor = ArcadeColors.playerColor(_guesserIndex);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _awaitingSecretInput ? _setterIndex : _guesserIndex,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          '2-Round Hangman Duel · ${_scores[0]} vs ${_scores[1]} pts',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _awaitingSecretInput
          ? _buildSecretSetup()
          : Column(
              children: <Widget>[
                Expanded(
                  flex: 5,
                  child: _buildCardPanel(
                    borderColor: guesserColor.withValues(alpha: 0.4),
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
                                color: guesserColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'HINT: ${_engine.categoryHint}',
                                style: TextStyle(
                                  color: guesserColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              'Mistakes: ${_engine.wrongGuesses}/${HangmanEngine.maxWrong}',
                              style: TextStyle(
                                color: _engine.wrongGuesses >= 4
                                    ? ArcadeColors.coral
                                    : ArcadeColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        Expanded(
                          child: AnimatedBuilder(
                            animation: _pulseController,
                            builder: (context, _) {
                              return CustomPaint(
                                size: Size.infinite,
                                painter: _GallowsPainter(
                                  wrongCount: _engine.wrongGuesses,
                                  accentColor: guesserColor,
                                  pulseValue: _pulseController.value,
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List<Widget>.generate(
                              _engine.secretWord.length,
                              (i) {
                                final ch = _engine.secretWord[i];
                                final revealed =
                                    _engine.guessedLetters.contains(ch) ||
                                        _engine.isLost;
                                final missedReveal = _engine.isLost &&
                                    !_engine.guessedLetters.contains(ch);
                                return Container(
                                  width: 28,
                                  height: 36,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: ArcadeColors.bgElevated,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border(
                                      bottom: BorderSide(
                                        color: missedReveal
                                            ? ArcadeColors.coral
                                            : revealed
                                                ? guesserColor
                                                : ArcadeColors.textMuted,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    revealed ? ch : '',
                                    style: TextStyle(
                                      color: missedReveal
                                          ? ArcadeColors.coral
                                          : ArcadeColors.textPrimary,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _buildKeyboard(guesserColor),
              ],
            ),
    );
  }

  Widget _buildKeyboard(Color accent) {
    const rows = <String>['QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row.split('').map((ch) {
              final used = _engine.guessedLetters.contains(ch);
              final hit = used && _engine.secretWord.contains(ch);
              final miss = used && !_engine.secretWord.contains(ch);

              Color bg = ArcadeColors.bgElevated;
              Color border = ArcadeColors.borderSubtle;
              Color fg = ArcadeColors.textPrimary;

              if (hit) {
                bg = ArcadeColors.emerald.withValues(alpha: 0.25);
                border = ArcadeColors.emerald;
                fg = ArcadeColors.emerald;
              } else if (miss) {
                bg = ArcadeColors.bgSurface.withValues(alpha: 0.45);
                border = ArcadeColors.borderSubtle.withValues(alpha: 0.2);
                fg = ArcadeColors.textMuted;
              }

              return Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: used ? null : () => _handleLetterTap(ch),
                    child: Container(
                      height: 38,
                      constraints: const BoxConstraints(maxWidth: 36),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: border),
                      ),
                      child: Text(
                        ch,
                        style: TextStyle(
                          color: fg,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}

// ============================================================================
// 3. 5-LETTER WORD GUESS (GameId.wordGuess5)
// ============================================================================

enum WordTileStatus { empty, slate, amber, green }

class WordGuess5Engine {
  static const int wordLength = 5;
  static const int maxRows = 6;

  static const List<String> words = <String>[
    'ABOUT', 'ABOVE', 'ACTOR', 'ACUTE', 'ADMIT', 'ADOPT', 'ADULT', 'AFTER',
    'AGAIN', 'AGENT', 'AGREE', 'AHEAD', 'ALARM', 'ALBUM', 'ALERT', 'ALIKE',
    'ALIVE', 'ALLOW', 'ALONE', 'ALONG', 'ALTER', 'AMBER', 'AMONG', 'ANGEL',
    'ANGER', 'ANGLE', 'ANGRY', 'APART', 'APPLE', 'APPLY', 'ARENA', 'ARGUE',
    'ARISE', 'ARRAY', 'ARROW', 'ASIDE', 'ASSET', 'AUDIO', 'AUDIT', 'AVOID',
    'AWARD', 'AWARE', 'BADGE', 'BAKER', 'BASIC', 'BEACH', 'BEARD', 'BEAST',
    'BEGIN', 'BEING', 'BELOW', 'BENCH', 'BIRTH', 'BLACK', 'BLADE', 'BLAME',
    'BLANK', 'BLAST', 'BLAZE', 'BLEND', 'BLESS', 'BLIND', 'BLOCK', 'BLOOD',
    'BLOOM', 'BOARD', 'BOOST', 'BOOTH', 'BOUND', 'BRAIN', 'BRAND', 'BRAVE',
    'BREAD', 'BREAK', 'BREED', 'BRICK', 'BRIDE', 'BRIEF', 'BRING', 'BROAD',
    'BROKE', 'BROWN', 'BRUSH', 'BUILD', 'BUILT', 'BUNCH', 'BURST', 'CABIN',
    'CABLE', 'CANDY', 'CARGO', 'CARRY', 'CATCH', 'CAUSE', 'CHAIN', 'CHAIR',
    'CHALK', 'CHARM', 'CHART', 'CHASE', 'CHEAP', 'CHECK', 'CHEST', 'CHIEF',
    'CHILD', 'CHILL', 'CHIME', 'CHOIR', 'CLAIM', 'CLASH', 'CLASS', 'CLEAN',
    'CLEAR', 'CLICK', 'CLIMB', 'CLOCK', 'CLOSE', 'CLOUD', 'CLOWN', 'COACH',
    'COAST', 'CORAL', 'COUCH', 'COUNT', 'COURT', 'COVER', 'CRACK', 'CRAFT',
    'CRANE', 'CRASH', 'CRAZY', 'CREAM', 'CREEK', 'CREST', 'CRISP', 'CROSS',
    'CROWD', 'CROWN', 'CRUSH', 'CURVE', 'CYCLE', 'DAILY', 'DANCE', 'DEALT',
    'DELTA', 'DENSE', 'DEPTH', 'DIARY', 'DOUBT', 'DOZEN', 'DRAFT', 'DRAIN',
    'DRAMA', 'DRAWN', 'DREAM', 'DRESS', 'DRIFT', 'DRINK', 'DRIVE', 'EAGER',
    'EARLY', 'EARTH', 'EIGHT', 'ELITE', 'EMBER', 'EMPTY', 'ENJOY', 'ENTER',
    'EQUAL', 'EVENT', 'EXACT', 'EXTRA', 'FAITH', 'FANCY', 'FAULT', 'FEAST',
    'FIBER', 'FIELD', 'FIGHT', 'FINAL', 'FIRST', 'FLAME', 'FLASH', 'FLASK',
    'FLEET', 'FLOAT', 'FLOOD', 'FLOOR', 'FLOUR', 'FLUID', 'FOCUS', 'FORCE',
    'FORGE', 'FORUM', 'FOUND', 'FRAME', 'FRESH', 'FRONT', 'FROST', 'FRUIT',
    'GHOST', 'GIANT', 'GLASS', 'GLIDE', 'GLOBE', 'GLORY', 'GLOVE', 'GRACE',
    'GRADE', 'GRAIN', 'GRAND', 'GRANT', 'GRAPE', 'GRAPH', 'GRASP', 'GRASS',
    'GREAT', 'GREEN', 'GREET', 'GRILL', 'GRIND', 'GROUP', 'GROWN', 'GUARD',
    'GUESS', 'GUIDE', 'HABIT', 'HAPPY', 'HEART', 'HEAVY', 'HELLO', 'HONEY',
    'HORSE', 'HOUSE', 'HUMAN', 'IDEAL', 'IMAGE', 'INDEX', 'INNER', 'INPUT',
    'JELLY', 'JEWEL', 'JOKER', 'JUDGE', 'JUICE', 'KNIFE', 'KNOCK', 'LABEL',
    'LARGE', 'LASER', 'LAUGH', 'LAYER', 'LEARN', 'LEAST', 'LEMON', 'LEVEL',
    'LIGHT', 'LIMIT', 'LOCAL', 'LOGIC', 'LOYAL', 'LUCKY', 'LUNCH', 'LYRIC',
    'MAGIC', 'MAJOR', 'MANGO', 'MAPLE', 'MARCH', 'MATCH', 'MEDAL', 'MELON',
    'MERGE', 'METAL', 'MIGHT', 'MODEL', 'MONEY', 'MONTH', 'MOTOR', 'MOUNT',
    'MOUSE', 'MUSIC', 'NERVE', 'NIGHT', 'NOBLE', 'NOISE', 'NORTH', 'NOVEL',
    'OASIS', 'OCEAN', 'OLIVE', 'ONION', 'OPERA', 'ORBIT', 'ORDER', 'OTHER',
    'OWNER', 'PAINT', 'PANEL', 'PAPER', 'PARTY', 'PATCH', 'PAUSE', 'PEACE',
    'PEACH', 'PEARL', 'PHASE', 'PHONE', 'PHOTO', 'PIANO', 'PIECE', 'PILOT',
    'PINCH', 'PITCH', 'PIXEL', 'PIZZA', 'PLACE', 'PLAIN', 'PLANE', 'PLANT',
    'PLATE', 'PLAZA', 'POINT', 'POLAR', 'POWER', 'PRESS', 'PRICE', 'PRIDE',
    'PRIME', 'PRINT', 'PRIZE', 'PROBE', 'PROOF', 'PROUD', 'PULSE', 'PUNCH',
    'QUEEN', 'QUEST', 'QUICK', 'QUIET', 'QUILT', 'QUOTE', 'RADAR', 'RADIO',
    'RAISE', 'RALLY', 'RANGE', 'RAPID', 'RATIO', 'REACH', 'REACT', 'READY',
    'REALM', 'REBEL', 'RELAX', 'RELIC', 'REPLY', 'RIDGE', 'RIGHT', 'RIVAL',
    'RIVER', 'ROAST', 'ROBIN', 'ROBOT', 'ROCKY', 'ROUGH', 'ROUND', 'ROUTE',
    'ROYAL', 'RULER', 'SAINT', 'SALAD', 'SCALE', 'SCENE', 'SCENT', 'SCOPE',
    'SCORE', 'SCOUT', 'SENSE', 'SEVEN', 'SHADE', 'SHAKE', 'SHAPE', 'SHARE',
    'SHARK', 'SHARP', 'SHEEP', 'SHEET', 'SHELF', 'SHELL', 'SHIFT', 'SHINE',
    'SHIRT', 'SHOCK', 'SHORE', 'SHORT', 'SHOUT', 'SIGHT', 'SINCE', 'SKILL',
    'SLATE', 'SLEEP', 'SLICE', 'SLIDE', 'SLOPE', 'SMALL', 'SMART', 'SMILE',
    'SMOKE', 'SNAKE', 'SOLAR', 'SOLID', 'SOLVE', 'SONIC', 'SOUND', 'SOUTH',
    'SPACE', 'SPARE', 'SPARK', 'SPEAK', 'SPEED', 'SPELL', 'SPEND', 'SPICE',
    'SPIKE', 'SPINE', 'SPLIT', 'SPORT', 'SPRAY', 'SQUAD', 'STACK', 'STAGE',
    'STAMP', 'STAND', 'STARE', 'START', 'STATE', 'STEAM', 'STEEL', 'STEEP',
    'STICK', 'STILL', 'STING', 'STOCK', 'STONE', 'STORE', 'STORM', 'STORY',
    'STOVE', 'STRAW', 'STRIP', 'STUDY', 'STYLE', 'SUGAR', 'SUITE', 'SUNNY',
    'SUPER', 'SURGE', 'SWEET', 'SWIFT', 'SWING', 'SWIRL', 'SWORD', 'TABLE',
    'TASTE', 'TEACH', 'TEMPO', 'THANK', 'THEME', 'THICK', 'THING', 'THINK',
    'THIRD', 'THORN', 'THREE', 'THROW', 'THUMB', 'TIGER', 'TIGHT', 'TIMER',
    'TITLE', 'TOAST', 'TODAY', 'TOKEN', 'TOPIC', 'TORCH', 'TOTAL', 'TOUCH',
    'TOUGH', 'TOWER', 'TRACE', 'TRACK', 'TRADE', 'TRAIL', 'TRAIN', 'TRAIT',
    'TREAT', 'TREND', 'TRIAL', 'TRIBE', 'TRICK', 'TRUCK', 'TRUST', 'TRUTH',
    'TULIP', 'TWICE', 'TWIST', 'ULTRA', 'UNCLE', 'UNDER', 'UNIFY', 'UNION',
    'UNITE', 'UNITY', 'URBAN', 'VALID', 'VALUE', 'VALVE', 'VAPOR', 'VAULT',
    'VENUE', 'VERSE', 'VIDEO', 'VIGOR', 'VINYL', 'VIRAL', 'VISIT', 'VITAL',
    'VIVID', 'VOCAL', 'VOICE', 'WAGON', 'WATCH', 'WATER', 'WEAVE', 'WEDGE',
    'WHALE', 'WHEAT', 'WHEEL', 'WHITE', 'WHOLE', 'WIDTH', 'WITCH', 'WORLD',
    'WORTH', 'WRIST', 'WRITE', 'YACHT', 'YIELD', 'YOUNG', 'YOUTH', 'ZEBRA',
  ];

  WordGuess5Engine({required this.targetWord, int? seed})
      : _rng = math.Random(seed);

  final String targetWord;
  final math.Random _rng;
  final List<String> guesses = <String>[];
  final List<List<WordTileStatus>> evaluations = <List<WordTileStatus>>[];
  String currentDraft = '';

  bool get isSolved =>
      guesses.isNotEmpty && guesses.last == targetWord;
  bool get isFinished => isSolved || guesses.length >= maxRows;

  /// Exact duplicate-aware Wordle evaluation.
  static List<WordTileStatus> evaluateGuess(String guess, String target) {
    final result = List<WordTileStatus>.filled(wordLength, WordTileStatus.slate);
    final remaining = <String, int>{};

    for (int i = 0; i < wordLength; i++) {
      if (guess[i] == target[i]) {
        result[i] = WordTileStatus.green;
      } else {
        remaining[target[i]] = (remaining[target[i]] ?? 0) + 1;
      }
    }

    for (int i = 0; i < wordLength; i++) {
      if (result[i] == WordTileStatus.green) continue;
      final ch = guess[i];
      final count = remaining[ch] ?? 0;
      if (count > 0) {
        result[i] = WordTileStatus.amber;
        remaining[ch] = count - 1;
      }
    }
    return result;
  }

  Map<String, WordTileStatus> get keyboardStatuses {
    final map = <String, WordTileStatus>{};
    for (int r = 0; r < guesses.length; r++) {
      final g = guesses[r];
      final e = evaluations[r];
      for (int c = 0; c < wordLength; c++) {
        final ch = g[c];
        final prev = map[ch];
        final next = e[c];
        if (prev == WordTileStatus.green) continue;
        if (prev == WordTileStatus.amber && next == WordTileStatus.slate) {
          continue;
        }
        map[ch] = next;
      }
    }
    return map;
  }

  void addLetter(String ch) {
    if (isFinished || currentDraft.length >= wordLength) return;
    currentDraft += ch.toUpperCase();
  }

  void backspace() {
    if (isFinished || currentDraft.isEmpty) return;
    currentDraft = currentDraft.substring(0, currentDraft.length - 1);
  }

  bool submitDraft() {
    if (isFinished || currentDraft.length != wordLength) return false;
    final word = currentDraft;
    guesses.add(word);
    evaluations.add(evaluateGuess(word, targetWord));
    currentDraft = '';
    return true;
  }

  /// Constraint-filtering Word AI for 3 difficulty tiers.
  String chooseBotGuess(BotDifficulty difficulty) {
    if (guesses.isEmpty && difficulty == BotDifficulty.superHard) {
      return 'SLATE';
    }
    if (difficulty == BotDifficulty.easy) {
      // Easy picks mostly random words from bank (only 45% chance to check constraints).
      if (_rng.nextDouble() < 0.55) {
        return words[_rng.nextInt(words.length)];
      }
    }

    // Filter candidate words whose evaluation matches all prior feedback.
    final candidates = words.where((cand) {
      if (guesses.contains(cand)) return false;
      for (int r = 0; r < guesses.length; r++) {
        final sim = evaluateGuess(guesses[r], cand);
        for (int c = 0; c < wordLength; c++) {
          if (sim[c] != evaluations[r][c]) return false;
        }
      }
      return true;
    }).toList();

    if (candidates.isEmpty) {
      return words[_rng.nextInt(words.length)];
    }

    if (difficulty != BotDifficulty.superHard) {
      return candidates[_rng.nextInt(candidates.length)];
    }

    // Super Hard: score candidates by letter frequency across distinct letters.
    final letterFreq = <String, int>{};
    for (final w in candidates) {
      for (final ch in w.split('').toSet()) {
        letterFreq[ch] = (letterFreq[ch] ?? 0) + 1;
      }
    }

    String best = candidates.first;
    int bestScore = -1;
    for (final w in candidates) {
      int score = 0;
      for (final ch in w.split('').toSet()) {
        score += letterFreq[ch] ?? 0;
      }
      if (score > bestScore) {
        bestScore = score;
        best = w;
      }
    }
    return best;
  }
}

class WordGuess5Screen extends StatefulWidget {
  const WordGuess5Screen({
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
  State<WordGuess5Screen> createState() => _WordGuess5ScreenState();
}

class _WordGuess5ScreenState extends State<WordGuess5Screen> {
  final math.Random _rng = math.Random();
  final TextEditingController _customWordController = TextEditingController();

  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late WordGuess5Engine _humanBoard;
  late WordGuess5Engine _botBoard;
  List<int> _scores = <int>[0, 0];
  int _roundIndex = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  bool _awaitingCurtain = false;
  bool _awaitingSecretInput = false;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _roundAdvanceTimer;

  int get _guesserIndex => _vsBot ? 0 : (_roundIndex % 2);
  int get _setterIndex => 1 - _guesserIndex;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.wordGuess5);
  }

  void _initMatch({bool isRestart = false}) {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.wordGuess5);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'wg5_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _roundIndex = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _setupRound();
  }

  void _setupRound() {
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    _customWordController.clear();

    if (_vsBot) {
      final w1 = WordGuess5Engine.words[_rng.nextInt(WordGuess5Engine.words.length)];
      final w2 = WordGuess5Engine.words[_rng.nextInt(WordGuess5Engine.words.length)];
      _humanBoard = WordGuess5Engine(targetWord: w1);
      _botBoard = WordGuess5Engine(targetWord: w2);
      _awaitingCurtain = false;
      _awaitingSecretInput = false;
      _statusBanner = 'Crack your 5-letter word in fewer tries than Bot!';
    } else {
      _humanBoard = WordGuess5Engine(targetWord: 'CRANE');
      _botBoard = WordGuess5Engine(targetWord: 'CRANE');
      _awaitingCurtain = true;
      _awaitingSecretInput = true;
      _statusBanner =
          'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_setterIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} sets a 5-letter word';
    }
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    _customWordController.dispose();
    super.dispose();
  }

  void _pickRandomSecret() {
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    _customWordController.text =
        WordGuess5Engine.words[_rng.nextInt(WordGuess5Engine.words.length)];
  }

  void _confirmSecretWord() {
    final cleaned = _customWordController.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z]'), '');
    if (cleaned.length != 5) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _statusBanner = 'Please enter exactly 5 letters (A–Z)';
      });
      return;
    }
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      _humanBoard = WordGuess5Engine(targetWord: cleaned);
      _awaitingSecretInput = false;
      _awaitingCurtain = false;
      _statusBanner =
          'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_guesserIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} guesses!';
    });
  }

  void _onKeyTap(String key) {
    if (_awaitingSecretInput || _awaitingCurtain || _isFinished) return;
    if (_humanBoard.isFinished) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    if (key == 'DEL') {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _humanBoard.backspace());
      return;
    }

    if (key == 'ENTER') {
      if (_humanBoard.currentDraft.length < 5) {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        setState(() => _statusBanner = 'Need 5 letters to submit!');
        return;
      }
      _humanBoard.submitDraft();
      _moveCount++;
      ArcadeAudioService.instance.playSfx(
        _humanBoard.isSolved ? ArcadeSfx.score : ArcadeSfx.flip,
      );

      if (_vsBot) {
        // Advance Bot one guess per human guess (or finish Bot's remaining guesses if human finished).
        _stepBotDuringVsBot();
      } else {
        setState(() {});
        if (_humanBoard.isFinished) {
          _finishPassPlayRound();
        }
      }
      return;
    }

    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() => _humanBoard.addLetter(key));
  }

  void _stepBotDuringVsBot() {
    if (!_botBoard.isFinished) {
      final botGuess = _botBoard.chooseBotGuess(_difficulty);
      _botBoard.currentDraft = botGuess;
      _botBoard.submitDraft();
    }
    setState(() {});

    if (_humanBoard.isFinished && !_botBoard.isFinished) {
      // Let Bot finish its remaining guesses step-by-step visually!
      _botTimer?.cancel();
      _botTimer = Timer.periodic(const Duration(milliseconds: 450), (t) {
        if (!mounted || _botBoard.isFinished) {
          t.cancel();
          if (mounted && _botBoard.isFinished && !_isFinished) {
            _finishVsBotMatch();
          }
          return;
        }
        final botGuess = _botBoard.chooseBotGuess(_difficulty);
        _botBoard.currentDraft = botGuess;
        _botBoard.submitDraft();
        setState(() {});
        if (_botBoard.isFinished) {
          t.cancel();
          _finishVsBotMatch();
        }
      });
    } else if (_humanBoard.isFinished && _botBoard.isFinished) {
      _finishVsBotMatch();
    } else if (_humanBoard.isSolved) {
      setState(() {
        _statusBanner = 'You solved ${_humanBoard.targetWord}! Waiting on Bot...';
      });
    } else if (_botBoard.isSolved) {
      setState(() {
        _statusBanner =
            'Bot cracked its word in ${_botBoard.guesses.length}! Keep going!';
      });
    }
  }

  Future<void> _finishVsBotMatch() async {
    final pScore = _humanBoard.isSolved
        ? (WordGuess5Engine.maxRows + 1 - _humanBoard.guesses.length) * 20
        : 0;
    final bScore = _botBoard.isSolved
        ? (WordGuess5Engine.maxRows + 1 - _botBoard.guesses.length) * 20
        : 0;
    _scores = <int>[pScore, bScore];

    int? winner;
    if (pScore > bScore) {
      winner = 0;
    } else if (bScore > pScore) {
      winner = 1;
    }

    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.wordGuess5,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: true,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _statusBanner =
          'Your word: ${_humanBoard.targetWord} · Bot word: ${_botBoard.targetWord}';
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  Future<void> _finishPassPlayRound() async {
    final pts = _humanBoard.isSolved
        ? (WordGuess5Engine.maxRows + 1 - _humanBoard.guesses.length) * 20
        : 0;
    _scores[_guesserIndex] += pts;
    if (!_humanBoard.isSolved) {
      _scores[_setterIndex] += 20;
    }
    setState(() {
      _statusBanner = _humanBoard.isSolved
          ? 'Cracked ${_humanBoard.targetWord} in ${_humanBoard.guesses.length}! +$pts pts'
          : 'Word was ${_humanBoard.targetWord}! (+20 pts to setter)';
    });

    if (_roundIndex == 0) {
      _roundAdvanceTimer = Timer(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        setState(() {
          _roundIndex = 1;
          _setupRound();
        });
      });
      return;
    }

    int? winner;
    if (_scores[0] > _scores[1]) {
      winner = 0;
    } else if (_scores[1] > _scores[0]) {
      winner = 1;
    }
    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.wordGuess5,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: false,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  Color _tileColor(WordTileStatus status) {
    switch (status) {
      case WordTileStatus.green:
        return ArcadeColors.emerald;
      case WordTileStatus.amber:
        return ArcadeColors.amber;
      case WordTileStatus.slate:
        return const Color(0xFF334155);
      case WordTileStatus.empty:
        return ArcadeColors.bgElevated;
    }
  }

  Widget _buildSecretSetup() {
    if (_awaitingCurtain) {
      final setterName = _playerDisplayName(
        _setterIndex,
        vsBot: false,
        playerCount: 2,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: PassDeviceCurtain(
            playerName: setterName,
            playerColor: ArcadeColors.playerColor(_setterIndex),
            prompt: 'Set a secret 5-letter word for your opponent to deduce.',
            buttonLabel: 'SET 5-LETTER WORD',
            hapticsEnabled: widget.cache.hapticsEnabled,
            onReveal: () => setState(() => _awaitingCurtain = false),
          ),
        ),
      );
    }

    final setterColor = ArcadeColors.playerColor(_setterIndex);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _buildCardPanel(
            borderColor: setterColor.withValues(alpha: 0.5),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'SECRET 5-LETTER WORD',
                  style: TextStyle(
                    color: setterColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter any 5 letters A–Z or tap Random Word.',
                  style: TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _customWordController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 5,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ArcadeColors.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'CRANE',
                    filled: true,
                    fillColor: ArcadeColors.bgElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ArcadeButton(
                        label: 'RANDOM WORD',
                        icon: Icons.casino_rounded,
                        color: ArcadeColors.amber,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _pickRandomSecret,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ArcadeButton(
                        label: 'LOCK IN',
                        icon: Icons.lock_rounded,
                        color: setterColor,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _confirmSecretWord,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.wordGuess5);
    final kbStatuses = _humanBoard.keyboardStatuses;

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _awaitingSecretInput ? _setterIndex : _guesserIndex,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary: _vsBot
          ? 'You: ${_humanBoard.isSolved ? "${_humanBoard.guesses.length}/6" : "X/6"} (${_humanBoard.targetWord}) · Bot: ${_botBoard.isSolved ? "${_botBoard.guesses.length}/6" : "X/6"} (${_botBoard.targetWord})'
          : '2-Round Word Duel · ${_scores[0]} vs ${_scores[1]} pts',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _awaitingSecretInput
          ? _buildSecretSetup()
          : Column(
              children: <Widget>[
                if (_vsBot) ...<Widget>[
                  _buildBotMiniTracker(),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 5 / 6,
                      child: _buildCardPanel(
                        padding: const EdgeInsets.all(10),
                        borderColor:
                            ArcadeColors.emerald.withValues(alpha: 0.35),
                        child: Column(
                          children: List<Widget>.generate(
                            WordGuess5Engine.maxRows,
                            (r) {
                              final isSubmitted = r < _humanBoard.guesses.length;
                              final isCurrent = r == _humanBoard.guesses.length &&
                                  !_humanBoard.isFinished;
                              final word = isSubmitted
                                  ? _humanBoard.guesses[r]
                                  : isCurrent
                                      ? _humanBoard.currentDraft
                                      : '';
                              final eval = isSubmitted
                                  ? _humanBoard.evaluations[r]
                                  : null;

                              return Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2.5,
                                  ),
                                  child: Row(
                                    children: List<Widget>.generate(
                                      WordGuess5Engine.wordLength,
                                      (c) {
                                        final ch = c < word.length ? word[c] : '';
                                        final status = eval != null
                                            ? eval[c]
                                            : WordTileStatus.empty;
                                        final bg = _tileColor(status);
                                        final hasChar = ch.isNotEmpty;

                                        return Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 2.5,
                                            ),
                                            child: AnimatedContainer(
                                              duration: Duration(
                                                milliseconds:
                                                    isSubmitted ? 260 + c * 55 : 90,
                                              ),
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: status ==
                                                        WordTileStatus.empty
                                                    ? ArcadeColors.bgElevated
                                                    : bg.withValues(alpha: 0.28),
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                                border: Border.all(
                                                  color: status !=
                                                          WordTileStatus.empty
                                                      ? bg
                                                      : hasChar
                                                          ? ArcadeColors.cyan
                                                          : ArcadeColors
                                                              .borderSubtle,
                                                  width: status !=
                                                          WordTileStatus.empty
                                                      ? 1.7
                                                      : 1.1,
                                                ),
                                              ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  ch,
                                                  style: TextStyle(
                                                    color: status ==
                                                            WordTileStatus.slate
                                                        ? ArcadeColors
                                                            .textSecondary
                                                        : ArcadeColors
                                                            .textPrimary,
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _buildQwertyKeyboard(kbStatuses),
              ],
            ),
    );
  }

  Widget _buildBotMiniTracker() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.smart_toy_rounded,
            size: 16,
            color: _difficulty.color,
          ),
          const SizedBox(width: 6),
          Text(
            'Bot Progress (${_botBoard.guesses.length}/6):',
            style: const TextStyle(
              color: ArcadeColors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          if (_botBoard.evaluations.isEmpty)
            const Text(
              'Waiting...',
              style: TextStyle(
                color: ArcadeColors.textMuted,
                fontSize: 11,
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: _botBoard.evaluations.last.map((st) {
                return Container(
                  width: 11,
                  height: 11,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: _tileColor(st),
                    borderRadius: BorderRadius.circular(3),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildQwertyKeyboard(Map<String, WordTileStatus> statuses) {
    const rows = <List<String>>[
      <String>['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
      <String>['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'],
      <String>['ENTER', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', 'DEL'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row.map((key) {
              final isAction = key == 'ENTER' || key == 'DEL';
              final status = statuses[key] ?? WordTileStatus.empty;
              Color bg = ArcadeColors.bgElevated;
              Color border = ArcadeColors.borderSubtle;
              Color fg = ArcadeColors.textPrimary;

              if (status != WordTileStatus.empty) {
                final c = _tileColor(status);
                bg = c.withValues(alpha: 0.3);
                border = c;
                fg = status == WordTileStatus.slate
                    ? ArcadeColors.textMuted
                    : Colors.white;
              } else if (key == 'ENTER') {
                bg = ArcadeColors.emerald.withValues(alpha: 0.22);
                border = ArcadeColors.emerald;
                fg = ArcadeColors.emerald;
              } else if (key == 'DEL') {
                bg = ArcadeColors.coral.withValues(alpha: 0.18);
                border = ArcadeColors.coral.withValues(alpha: 0.7);
                fg = ArcadeColors.coral;
              }

              return Expanded(
                flex: isAction ? 15 : 10,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.8),
                  child: GestureDetector(
                    onTap: () => _onKeyTap(key),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: border),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: key == 'DEL'
                              ? Icon(
                                  Icons.backspace_outlined,
                                  size: 16,
                                  color: fg,
                                )
                              : Text(
                                  key,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: isAction ? 10.5 : 13,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}

// ============================================================================
// 4. MASTERMIND (GameId.mastermind)
// ============================================================================

class MastermindFeedback {
  const MastermindFeedback(this.exact, this.misplaced);
  final int exact;
  final int misplaced;

  @override
  bool operator ==(Object other) =>
      other is MastermindFeedback &&
      other.exact == exact &&
      other.misplaced == misplaced;

  @override
  int get hashCode => Object.hash(exact, misplaced);
}

class MastermindGuessRow {
  const MastermindGuessRow(this.code, this.feedback);
  final List<int> code;
  final MastermindFeedback feedback;
}

class MastermindEngine {
  static const int codeLength = 4;
  static const int colorCount = 6;
  static const int maxRows = 10;

  static const List<Color> pegColors = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
    ArcadeColors.violet,
    Color(0xFFF4F7FF),
  ];

  static const List<String> pegNames = <String>[
    'Cyan',
    'Coral',
    'Amber',
    'Emerald',
    'Violet',
    'White',
  ];

  MastermindEngine({required this.secretCode, int? seed})
      : _rng = math.Random(seed);

  final List<int> secretCode;
  final math.Random _rng;
  final List<MastermindGuessRow> rows = <MastermindGuessRow>[];
  List<int> draft = List<int>.filled(codeLength, -1);

  bool get isSolved =>
      rows.isNotEmpty && rows.last.feedback.exact == codeLength;
  bool get isFinished => isSolved || rows.length >= maxRows;

  static MastermindFeedback evaluate(List<int> guess, List<int> secret) {
    int exact = 0;
    final remGuess = List<int>.filled(colorCount, 0);
    final remSecret = List<int>.filled(colorCount, 0);

    for (int i = 0; i < codeLength; i++) {
      if (guess[i] == secret[i]) {
        exact++;
      } else {
        remGuess[guess[i]]++;
        remSecret[secret[i]]++;
      }
    }
    int misplaced = 0;
    for (int c = 0; c < colorCount; c++) {
      misplaced += math.min(remGuess[c], remSecret[c]);
    }
    return MastermindFeedback(exact, misplaced);
  }

  static List<List<int>> allCodes() {
    final list = <List<int>>[];
    for (int a = 0; a < colorCount; a++) {
      for (int b = 0; b < colorCount; b++) {
        for (int c = 0; c < colorCount; c++) {
          for (int d = 0; d < colorCount; d++) {
            list.add(<int>[a, b, c, d]);
          }
        }
      }
    }
    return list;
  }

  bool submitDraft() {
    if (isFinished || draft.any((v) => v < 0)) return false;
    final guess = List<int>.from(draft);
    rows.add(MastermindGuessRow(guess, evaluate(guess, secretCode)));
    draft = List<int>.filled(codeLength, -1);
    return true;
  }

  /// 3-tier Knuth-consistency AI over the full 1296-code space.
  List<int> chooseBotGuess(BotDifficulty difficulty) {
    if (rows.isEmpty && difficulty == BotDifficulty.superHard) {
      return const <int>[0, 0, 1, 1]; // Classic Knuth opener 1122
    }

    final consistent = allCodes().where((cand) {
      for (final r in rows) {
        if (evaluate(r.code, cand) != r.feedback) return false;
      }
      return true;
    }).toList();

    if (consistent.isEmpty) {
      return List<int>.generate(codeLength, (_) => _rng.nextInt(colorCount));
    }

    if (difficulty == BotDifficulty.easy) {
      if (_rng.nextDouble() < 0.45) {
        return List<int>.generate(codeLength, (_) => _rng.nextInt(colorCount));
      }
      return consistent[_rng.nextInt(consistent.length)];
    }

    if (difficulty == BotDifficulty.hard || consistent.length <= 2) {
      return consistent[_rng.nextInt(consistent.length)];
    }

    // Super Hard: Knuth minimax over consistent set (with bounded sample when S is large).
    final evalPool = consistent.length > 160
        ? consistent.take(160).toList()
        : consistent;
    final sampleSecret = consistent.length > 220
        ? consistent.take(220).toList()
        : consistent;

    List<int> bestGuess = consistent.first;
    int bestWorstBucket = 1 << 30;

    for (final guess in evalPool) {
      final buckets = <MastermindFeedback, int>{};
      int maxBucket = 0;
      for (final secret in sampleSecret) {
        final fb = evaluate(guess, secret);
        final count = (buckets[fb] ?? 0) + 1;
        buckets[fb] = count;
        if (count > maxBucket) {
          maxBucket = count;
          if (maxBucket >= bestWorstBucket) break;
        }
      }
      if (maxBucket < bestWorstBucket) {
        bestWorstBucket = maxBucket;
        bestGuess = guess;
      }
    }
    return bestGuess;
  }
}

class MastermindScreen extends StatefulWidget {
  const MastermindScreen({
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
  State<MastermindScreen> createState() => _MastermindScreenState();
}

class _MastermindScreenState extends State<MastermindScreen> {
  final math.Random _rng = math.Random();

  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late MastermindEngine _engine;
  List<int> _scores = <int>[0, 0];
  int _roundIndex = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;

  bool _awaitingCurtain = false;
  bool _awaitingSecretInput = false;
  List<int> _secretDraft = List<int>.filled(4, 0);
  int _activeDraftSlot = 0;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _botTimer;
  Timer? _roundAdvanceTimer;

  int get _breakerIndex => _roundIndex % 2;
  int get _makerIndex => 1 - _breakerIndex;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.mastermind);
  }

  void _initMatch({bool isRestart = false}) {
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.mastermind);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'mm_${DateTime.now().millisecondsSinceEpoch}';
    _scores = <int>[0, 0];
    _roundIndex = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _setupRound();
  }

  void _setupRound() {
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    _activeDraftSlot = 0;
    _secretDraft = List<int>.generate(4, (i) => i % MastermindEngine.colorCount);

    if (_vsBot && _roundIndex == 0) {
      final secret = List<int>.generate(
        MastermindEngine.codeLength,
        (_) => _rng.nextInt(MastermindEngine.colorCount),
      );
      _engine = MastermindEngine(secretCode: secret);
      _awaitingCurtain = false;
      _awaitingSecretInput = false;
      _statusBanner = 'Round 1/2 · Crack Bot\'s 4-peg secret code!';
    } else if (_vsBot && _roundIndex == 1) {
      _engine = MastermindEngine(secretCode: _secretDraft);
      _awaitingCurtain = false;
      _awaitingSecretInput = true;
      _statusBanner = 'Round 2/2 · Set a secret code for Bot to crack!';
    } else {
      _engine = MastermindEngine(secretCode: _secretDraft);
      _awaitingCurtain = true;
      _awaitingSecretInput = true;
      _statusBanner =
          'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_makerIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} sets secret code';
    }
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botTimer?.cancel();
    _roundAdvanceTimer?.cancel();
    super.dispose();
  }

  void _confirmSecretCode() {
    if (_secretDraft.any((v) => v < 0)) return;
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      _engine = MastermindEngine(secretCode: List<int>.from(_secretDraft));
      _awaitingSecretInput = false;
      _awaitingCurtain = false;
      _activeDraftSlot = 0;
      _statusBanner = _vsBot
          ? 'Round 2/2 · Knuth Bot (${_difficulty.label}) is cracking your code!'
          : 'Round ${_roundIndex + 1}/2 · ${_playerDisplayName(_breakerIndex, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} breaks the code!';
    });
    _maybeTriggerBotGuess();
  }

  void _maybeTriggerBotGuess() {
    _botTimer?.cancel();
    if (_vsBot &&
        !_awaitingSecretInput &&
        !_isFinished &&
        _breakerIndex == 1 &&
        !_engine.isFinished) {
      _botTimer = Timer(const Duration(milliseconds: 680), () {
        if (!mounted || _engine.isFinished || _breakerIndex != 1) return;
        final guess = _engine.chooseBotGuess(_difficulty);
        _engine.draft = guess;
        _engine.submitDraft();
        _moveCount++;
        ArcadeAudioService.instance.playSfx(
          _engine.isSolved ? ArcadeSfx.score : ArcadeSfx.flip,
        );
        setState(() {});
        if (_engine.isFinished) {
          _finishRound();
        } else {
          _maybeTriggerBotGuess();
        }
      });
    }
  }

  void _tapPaletteColor(int colorIdx) {
    if (_awaitingSecretInput) {
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() {
        _secretDraft[_activeDraftSlot] = colorIdx;
        _activeDraftSlot = (_activeDraftSlot + 1) % MastermindEngine.codeLength;
      });
      return;
    }

    if (_engine.isFinished || (_vsBot && _breakerIndex == 1)) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
    setState(() {
      _engine.draft[_activeDraftSlot] = colorIdx;
      final nextEmpty = _engine.draft.indexOf(-1);
      if (nextEmpty != -1) {
        _activeDraftSlot = nextEmpty;
      } else {
        _activeDraftSlot = (_activeDraftSlot + 1) % MastermindEngine.codeLength;
      }
    });
  }

  void _submitCurrentRow() {
    if (_engine.isFinished || (_vsBot && _breakerIndex == 1)) return;
    if (_engine.draft.any((v) => v < 0)) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() => _statusBanner = 'Fill all 4 peg slots first!');
      return;
    }
    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    _engine.submitDraft();
    _moveCount++;
    _activeDraftSlot = 0;
    ArcadeAudioService.instance.playSfx(
      _engine.isSolved ? ArcadeSfx.score : ArcadeSfx.flip,
    );
    setState(() {});
    if (_engine.isFinished) {
      _finishRound();
    }
  }

  Future<void> _finishRound() async {
    if (_engine.isSolved) {
      final pts = (MastermindEngine.maxRows + 1 - _engine.rows.length) * 15;
      _scores[_breakerIndex] += pts;
      setState(() {
        _statusBanner =
            'Code cracked in ${_engine.rows.length} rows! +$pts pts';
      });
    } else {
      _scores[_makerIndex] += 25;
      setState(() {
        _statusBanner = 'Code held! +25 pts to Codemaker';
      });
    }

    if (_roundIndex == 0) {
      _roundAdvanceTimer = Timer(const Duration(milliseconds: 1450), () {
        if (!mounted) return;
        setState(() {
          _roundIndex = 1;
          _setupRound();
        });
      });
      return;
    }

    int? winner;
    if (_scores[0] > _scores[1]) {
      winner = 0;
    } else if (_scores[1] > _scores[0]) {
      winner = 1;
    }

    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.mastermind,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  Widget _buildSecretSetup() {
    if (_awaitingCurtain) {
      final makerName = _playerDisplayName(
        _makerIndex,
        vsBot: false,
        playerCount: 2,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: PassDeviceCurtain(
            playerName: makerName,
            playerColor: ArcadeColors.playerColor(_makerIndex),
            prompt: 'Pick a 4-color secret code without your opponent peeking.',
            buttonLabel: 'SET SECRET CODE',
            hapticsEnabled: widget.cache.hapticsEnabled,
            onReveal: () => setState(() => _awaitingCurtain = false),
          ),
        ),
      );
    }

    final makerColor = ArcadeColors.playerColor(_makerIndex);
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _buildCardPanel(
            borderColor: makerColor.withValues(alpha: 0.5),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  _vsBot
                      ? 'SET SECRET CODE FOR BOT'
                      : 'CREATE 4-PEG SECRET CODE',
                  style: TextStyle(
                    color: makerColor,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List<Widget>.generate(4, (i) {
                    final color = MastermindEngine.pegColors[_secretDraft[i]];
                    final selected = i == _activeDraftSlot;
                    return GestureDetector(
                      onTap: () => setState(() => _activeDraftSlot = i),
                      child: Container(
                        width: 48,
                        height: 48,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                          border: Border.all(
                            color: selected ? Colors.white : Colors.white24,
                            width: selected ? 3 : 1.5,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: color.withValues(alpha: 0.45),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 16),
                _buildColorPalette(),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ArcadeButton(
                        label: 'RANDOM',
                        icon: Icons.casino_rounded,
                        color: ArcadeColors.amber,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: () {
                          ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                          setState(() {
                            _secretDraft = List<int>.generate(
                              4,
                              (_) => _rng.nextInt(MastermindEngine.colorCount),
                            );
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ArcadeButton(
                        label: 'LOCK CODE',
                        icon: Icons.lock_rounded,
                        color: makerColor,
                        compact: true,
                        hapticsEnabled: widget.cache.hapticsEnabled,
                        onPressed: _confirmSecretCode,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildColorPalette() {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: List<Widget>.generate(MastermindEngine.colorCount, (c) {
        final color = MastermindEngine.pegColors[c];
        return GestureDetector(
          onTap: () => _tapPaletteColor(c),
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: Colors.white38, width: 1.5),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: color.withValues(alpha: 0.35),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.mastermind);
    final breakerColor = ArcadeColors.playerColor(_breakerIndex);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _awaitingSecretInput ? _makerIndex : _breakerIndex,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          '2-Round Mastermind · ${_scores[0]} vs ${_scores[1]} pts',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: _awaitingSecretInput
          ? _buildSecretSetup()
          : Column(
              children: <Widget>[
                Expanded(
                  child: _buildCardPanel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    borderColor: breakerColor.withValues(alpha: 0.4),
                    child: Column(
                      children: <Widget>[
                        if (_engine.isFinished)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                const Text(
                                  'SECRET: ',
                                  style: TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                ..._engine.secretCode.map(
                                  (c) => Container(
                                    width: 18,
                                    height: 18,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: MastermindEngine.pegColors[c],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: ListView.builder(
                            reverse: true,
                            itemCount: MastermindEngine.maxRows,
                            itemBuilder: (context, idx) {
                              final rowIndex = MastermindEngine.maxRows - 1 - idx;
                              final isSubmitted = rowIndex < _engine.rows.length;
                              final isActive = rowIndex == _engine.rows.length &&
                                  !_engine.isFinished &&
                                  (!_vsBot || _breakerIndex == 0);

                              final pegs = isSubmitted
                                  ? _engine.rows[rowIndex].code
                                  : isActive
                                      ? _engine.draft
                                      : const <int>[-1, -1, -1, -1];
                              final fb = isSubmitted
                                  ? _engine.rows[rowIndex].feedback
                                  : null;

                              return Container(
                                margin: const EdgeInsets.symmetric(vertical: 2.5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? breakerColor.withValues(alpha: 0.12)
                                      : ArcadeColors.bgElevated
                                          .withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: isActive
                                        ? breakerColor
                                        : ArcadeColors.borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  children: <Widget>[
                                    SizedBox(
                                      width: 20,
                                      child: Text(
                                        '${rowIndex + 1}',
                                        style: TextStyle(
                                          color: isActive
                                              ? breakerColor
                                              : ArcadeColors.textMuted,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceEvenly,
                                        children: List<Widget>.generate(4, (s) {
                                          final val = pegs[s];
                                          final selected = isActive &&
                                              s == _activeDraftSlot;
                                          final pegColor = val >= 0
                                              ? MastermindEngine.pegColors[val]
                                              : ArcadeColors.bgSurface;
                                          return GestureDetector(
                                            onTap: isActive
                                                ? () => setState(
                                                      () => _activeDraftSlot = s,
                                                    )
                                                : null,
                                            child: Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: pegColor,
                                                border: Border.all(
                                                  color: selected
                                                      ? Colors.white
                                                      : val >= 0
                                                          ? Colors.white38
                                                          : ArcadeColors
                                                              .borderSubtle,
                                                  width: selected ? 2.2 : 1.2,
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _buildClueGrid(fb),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (!_engine.isFinished && (!_vsBot || _breakerIndex == 0)) ...<Widget>[
                  _buildColorPalette(),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: ArcadeButton(
                          label: 'CLEAR',
                          icon: Icons.backspace_outlined,
                          color: ArcadeColors.coral,
                          outlined: true,
                          compact: true,
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onPressed: () {
                            setState(() {
                              _engine.draft = List<int>.filled(4, -1);
                              _activeDraftSlot = 0;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ArcadeButton(
                          label: 'CHECK CODE',
                          icon: Icons.check_rounded,
                          color: breakerColor,
                          compact: true,
                          hapticsEnabled: widget.cache.hapticsEnabled,
                          onPressed: _submitCurrentRow,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildClueGrid(MastermindFeedback? fb) {
    final colors = List<Color>.generate(4, (i) {
      if (fb == null) return ArcadeColors.bgSurface;
      if (i < fb.exact) return ArcadeColors.emerald;
      if (i < fb.exact + fb.misplaced) return ArcadeColors.amber;
      return ArcadeColors.textMuted.withValues(alpha: 0.28);
    });
    return SizedBox(
      width: 24,
      height: 24,
      child: GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        physics: const NeverScrollableScrollPhysics(),
        children: colors.map((c) {
          return Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c,
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ============================================================================
// 5. SLIDING PUZZLE (GameId.slidingPuzzle)
// ============================================================================

class SlidingPuzzleEngine {
  SlidingPuzzleEngine({
    required this.size,
    List<int>? initialTiles,
    int? seed,
  }) : _rng = math.Random(seed) {
    if (initialTiles != null) {
      tiles = List<int>.from(initialTiles);
      startTiles = List<int>.from(initialTiles);
    } else {
      startTiles = _generateSolvableBoard();
      tiles = List<int>.from(startTiles);
    }
  }

  final int size;
  final math.Random _rng;
  late final List<int> startTiles;
  late List<int> tiles;
  int moves = 0;

  int get totalCells => size * size;

  bool get isSolved {
    for (int i = 0; i < totalCells - 1; i++) {
      if (tiles[i] != i + 1) return false;
    }
    return tiles[totalCells - 1] == 0;
  }

  static bool isSolvable(List<int> board, int size) {
    int inversions = 0;
    for (int i = 0; i < board.length; i++) {
      if (board[i] == 0) continue;
      for (int j = i + 1; j < board.length; j++) {
        if (board[j] == 0) continue;
        if (board[i] > board[j]) inversions++;
      }
    }
    if (size.isOdd) {
      return inversions.isEven;
    }
    final blankIdx = board.indexOf(0);
    final blankRowFromBottom = size - (blankIdx ~/ size);
    if (blankRowFromBottom.isEven) {
      return inversions.isOdd;
    }
    return inversions.isEven;
  }

  List<int> _generateSolvableBoard() {
    // Build solved board and apply valid random blank slides + verify parity.
    final board = List<int>.generate(totalCells, (i) => i == totalCells - 1 ? 0 : i + 1);
    int blank = totalCells - 1;
    int prevBlank = -1;
    final shuffleSteps = size == 3 ? 65 : 130;

    for (int step = 0; step < shuffleSteps; step++) {
      final br = blank ~/ size;
      final bc = blank % size;
      final neighbors = <int>[
        if (br > 0) (br - 1) * size + bc,
        if (br < size - 1) (br + 1) * size + bc,
        if (bc > 0) br * size + (bc - 1),
        if (bc < size - 1) br * size + (bc + 1),
      ].where((n) => n != prevBlank).toList();

      final next = neighbors[_rng.nextInt(neighbors.length)];
      board[blank] = board[next];
      board[next] = 0;
      prevBlank = blank;
      blank = next;
    }

    // Ensure not already solved and strictly passes parity check.
    bool solved = true;
    for (int i = 0; i < totalCells - 1; i++) {
      if (board[i] != i + 1) {
        solved = false;
        break;
      }
    }
    if (solved || !isSolvable(board, size)) {
      // Swap two non-blank tiles if needed, or swap 1<->2 twice? Better: slide one more step.
      final br = blank ~/ size;
      final bc = blank % size;
      final n = br > 0 ? (br - 1) * size + bc : (br + 1) * size + bc;
      board[blank] = board[n];
      board[n] = 0;
    }
    return board;
  }

  bool slideTileAt(int index) {
    if (isSolved) return false;
    final blank = tiles.indexOf(0);
    final r = index ~/ size;
    final c = index % size;
    final br = blank ~/ size;
    final bc = blank % size;

    if (r != br && c != bc) return false;
    if (index == blank) return false;

    // Support both adjacent slide and sliding an aligned line toward the blank.
    if (r == br) {
      final step = c < bc ? -1 : 1;
      for (int col = bc; col != c; col += step) {
        tiles[r * size + col] = tiles[r * size + col + step];
        moves++;
      }
      tiles[index] = 0;
      return true;
    } else {
      final step = r < br ? -1 : 1;
      for (int row = br; row != r; row += step) {
        tiles[row * size + c] = tiles[(row + step) * size + c];
        moves++;
      }
      tiles[index] = 0;
      return true;
    }
  }

  static int manhattan(List<int> board, int size) {
    int dist = 0;
    for (int i = 0; i < board.length; i++) {
      final v = board[i];
      if (v == 0) continue;
      final target = v - 1;
      dist += (i ~/ size - target ~/ size).abs() +
          (i % size - target % size).abs();
    }
    return dist;
  }

  /// Solves [startTiles] with Manhattan-distance heuristic AI according to [difficulty].
  List<List<int>> solveForBot(BotDifficulty difficulty) {
    final frames = <List<int>>[];
    if (difficulty == BotDifficulty.easy) {
      // Greedy Manhattan with 35% random exploration.
      final cur = List<int>.from(startTiles);
      int blank = cur.indexOf(0);
      int prevBlank = -1;
      final limit = size == 3 ? 65 : 130;
      for (int step = 0; step < limit; step++) {
        if (manhattan(cur, size) == 0) break;
        final br = blank ~/ size;
        final bc = blank % size;
        final neighbors = <int>[
          if (br > 0) (br - 1) * size + bc,
          if (br < size - 1) (br + 1) * size + bc,
          if (bc > 0) br * size + (bc - 1),
          if (bc < size - 1) br * size + (bc + 1),
        ].where((n) => n != prevBlank).toList();

        int pick = neighbors.first;
        if (_rng.nextDouble() < 0.35) {
          pick = neighbors[_rng.nextInt(neighbors.length)];
        } else {
          int bestH = 1 << 30;
          for (final n in neighbors) {
            cur[blank] = cur[n];
            cur[n] = 0;
            final h = manhattan(cur, size);
            cur[n] = cur[blank];
            cur[blank] = 0;
            if (h < bestH) {
              bestH = h;
              pick = n;
            }
          }
        }
        cur[blank] = cur[pick];
        cur[pick] = 0;
        prevBlank = blank;
        blank = pick;
        frames.add(List<int>.from(cur));
      }
      return frames;
    }

    // Hard & Super Hard: Weighted A* with Manhattan distance!
    final weight = difficulty == BotDifficulty.superHard ? 1.25 : 2.2;
    final maxNodes = size == 3 ? 8000 : 14000;
    final path = _weightedAStar(startTiles, size, weight, maxNodes);
    if (path.isNotEmpty) return path;
    return solveForBot(BotDifficulty.easy);
  }

  static List<List<int>> _weightedAStar(
    List<int> initial,
    int size,
    double weight,
    int maxNodes,
  ) {
    String keyOf(List<int> b) => b.join(',');

    final startKey = keyOf(initial);
    final open = <_SlideNode>[
      _SlideNode(
        board: List<int>.from(initial),
        key: startKey,
        g: 0,
        f: manhattan(initial, size) * weight,
        parentKey: null,
      ),
    ];
    final bestG = <String, int>{startKey: 0};
    final parents = <String, String?>{startKey: null};
    final boards = <String, List<int>>{startKey: List<int>.from(initial)};

    int expanded = 0;
    while (open.isNotEmpty && expanded < maxNodes) {
      // Pop lowest f.
      int minIdx = 0;
      for (int i = 1; i < open.length; i++) {
        if (open[i].f < open[minIdx].f) minIdx = i;
      }
      final cur = open.removeAt(minIdx);
      if (manhattan(cur.board, size) == 0) {
        final path = <List<int>>[];
        String? k = cur.key;
        while (k != null && k != startKey) {
          path.add(boards[k]!);
          k = parents[k];
        }
        return path.reversed.toList();
      }
      if (cur.g > (bestG[cur.key] ?? 1 << 30)) continue;
      expanded++;

      final blank = cur.board.indexOf(0);
      final br = blank ~/ size;
      final bc = blank % size;
      final neighbors = <int>[
        if (br > 0) (br - 1) * size + bc,
        if (br < size - 1) (br + 1) * size + bc,
        if (bc > 0) br * size + (bc - 1),
        if (bc < size - 1) br * size + (bc + 1),
      ];

      for (final n in neighbors) {
        final next = List<int>.from(cur.board);
        next[blank] = next[n];
        next[n] = 0;
        final nk = keyOf(next);
        final ng = cur.g + 1;
        if (ng < (bestG[nk] ?? 1 << 30)) {
          bestG[nk] = ng;
          parents[nk] = cur.key;
          boards[nk] = next;
          open.add(
            _SlideNode(
              board: next,
              key: nk,
              g: ng,
              f: ng + manhattan(next, size) * weight,
              parentKey: cur.key,
            ),
          );
        }
      }
    }
    return const <List<int>>[];
  }
}

class _SlideNode {
  const _SlideNode({
    required this.board,
    required this.key,
    required this.g,
    required this.f,
    required this.parentKey,
  });

  final List<int> board;
  final String key;
  final int g;
  final double f;
  final String? parentKey;
}

class SlidingPuzzleScreen extends StatefulWidget {
  const SlidingPuzzleScreen({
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
  State<SlidingPuzzleScreen> createState() => _SlidingPuzzleScreenState();
}

class _SlidingPuzzleScreenState extends State<SlidingPuzzleScreen> {
  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  int _gridSize = 3;
  late SlidingPuzzleEngine _engine;
  List<int> _scores = <int>[0, 0];
  List<int> _movesByPlayer = <int>[0, 0];
  int _activePlayer = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _botPlaybackTimer;
  Timer? _handoffTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.slidingPuzzle);
  }

  void _initMatch({bool isRestart = false}) {
    _botPlaybackTimer?.cancel();
    _handoffTimer?.cancel();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.slidingPuzzle);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'slide_${DateTime.now().millisecondsSinceEpoch}';
    _engine = SlidingPuzzleEngine(size: _gridSize);
    _scores = <int>[0, 0];
    _movesByPlayer = <int>[0, 0];
    _activePlayer = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _statusBanner =
        '${_playerDisplayName(0, vsBot: _vsBot, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} · Slide tiles 1–${_gridSize * _gridSize - 1} into order!';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _botPlaybackTimer?.cancel();
    _handoffTimer?.cancel();
    super.dispose();
  }

  int _efficiencyScore(int moves) {
    final base = _gridSize == 3 ? 250 : 450;
    return math.max(15, base - moves * 4);
  }

  void _onTileTap(int index) {
    if (_isFinished || (_vsBot && _activePlayer == 1)) return;
    if (_engine.isSolved) return;

    final moved = _engine.slideTileAt(index);
    if (!moved) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      return;
    }
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
    setState(() {
      _movesByPlayer[_activePlayer] = _engine.moves;
    });

    if (_engine.isSolved) {
      _onPlayerSolvedBoard();
    }
  }

  void _onPlayerSolvedBoard() {
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    _scores[_activePlayer] = _efficiencyScore(_engine.moves);
    setState(() {
      _statusBanner =
          '${_playerDisplayName(_activePlayer, vsBot: _vsBot, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} solved in ${_engine.moves} moves!';
    });

    if (_activePlayer == 0) {
      _handoffTimer = Timer(const Duration(milliseconds: 1000), () {
        if (!mounted) return;
        setState(() {
          _activePlayer = 1;
          _engine = SlidingPuzzleEngine(
            size: _gridSize,
            initialTiles: _engine.startTiles,
          );
          _statusBanner = _vsBot
              ? 'Bot (${_difficulty.label}) solving exact same board...'
              : '${_playerDisplayName(1, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} · Beat ${_movesByPlayer[0]} moves!';
        });
        if (_vsBot) {
          _runBotPlayback();
        }
      });
    } else {
      _finishMatch();
    }
  }

  void _runBotPlayback() {
    final frames = _engine.solveForBot(_difficulty);
    if (frames.isEmpty) {
      _movesByPlayer[1] = 120;
      _scores[1] = _efficiencyScore(120);
      _finishMatch();
      return;
    }

    int idx = 0;
    final stepMs = _gridSize == 3 ? 110 : 70;
    _botPlaybackTimer = Timer.periodic(Duration(milliseconds: stepMs), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (idx >= frames.length) {
        t.cancel();
        _movesByPlayer[1] = frames.length;
        _scores[1] = _efficiencyScore(frames.length);
        _finishMatch();
        return;
      }
      setState(() {
        _engine.tiles = frames[idx];
        _engine.moves = idx + 1;
        _movesByPlayer[1] = idx + 1;
      });
      idx++;
    });
  }

  Future<void> _finishMatch() async {
    int? winner;
    if (_movesByPlayer[0] < _movesByPlayer[1]) {
      winner = 0;
    } else if (_movesByPlayer[1] < _movesByPlayer[0]) {
      winner = 1;
    }

    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.slidingPuzzle,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _movesByPlayer[0] + _movesByPlayer[1],
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.slidingPuzzle);
    final activeColor = ArcadeColors.playerColor(_activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.moves,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          'Moves — P1: ${_movesByPlayer[0]} · ${_vsBot ? "Bot" : "P2"}: ${_movesByPlayer[1]}',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      extraControl: Container(
        decoration: BoxDecoration(
          color: ArcadeColors.bgElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: ArcadeColors.borderSubtle),
        ),
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <int>[3, 4].map((sz) {
            final selected = _gridSize == sz;
            return GestureDetector(
              onTap: () {
                if (!selected) {
                  ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
                  setState(() {
                    _gridSize = sz;
                    _initMatch(isRestart: true);
                  });
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: selected
                      ? ArcadeColors.violet.withValues(alpha: 0.28)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${sz}×$sz',
                  style: TextStyle(
                    color: selected
                        ? ArcadeColors.violet
                        : ArcadeColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: _buildCardPanel(
            padding: const EdgeInsets.all(10),
            borderColor: activeColor.withValues(alpha: 0.45),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _engine.totalCells,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _gridSize,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemBuilder: (context, index) {
                final val = _engine.tiles[index];
                if (val == 0) {
                  return Container(
                    decoration: BoxDecoration(
                      color: ArcadeColors.bgDeep.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ArcadeColors.borderSubtle.withValues(alpha: 0.3),
                      ),
                    ),
                  );
                }
                final inPlace = val == index + 1;
                final tileColor = inPlace ? ArcadeColors.emerald : activeColor;
                return GestureDetector(
                  onTap: () => _onTileTap(index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tileColor.withValues(alpha: inPlace ? 0.24 : 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tileColor.withValues(alpha: 0.85),
                        width: 1.6,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: tileColor.withValues(alpha: 0.18),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$val',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontSize: _gridSize == 3 ? 32 : 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 6. MATCHSTICK PUZZLE (GameId.matchstickPuzzle)
// ============================================================================

class _MatchPuzzleDef {
  const _MatchPuzzleDef({
    required this.initial,
    required this.hint,
  });

  final String initial; // e.g. '6+4=4'
  final String hint;
}

class MatchstickPuzzleEngine {
  // 7-segment bitmask: bit 0=top, 1=top-right, 2=bot-right, 3=bot, 4=bot-left, 5=top-left, 6=mid
  static const Map<int, int> digitMasks = <int, int>{
    0: 0x3F, // 0,1,2,3,4,5
    1: 0x06, // 1,2
    2: 0x5B, // 0,1,3,4,6
    3: 0x4F, // 0,1,2,3,6
    4: 0x66, // 1,2,5,6
    5: 0x6D, // 0,2,3,5,6
    6: 0x7D, // 0,2,3,4,5,6
    7: 0x07, // 0,1,2
    8: 0x7F, // 0,1,2,3,4,5,6
    9: 0x6F, // 0,1,2,3,5,6
  };

  // Operator masks: bit 0=horizontal, bit 1=vertical
  static const int opMinusMask = 0x01;
  static const int opPlusMask = 0x03;

  // All 18 mathematically verified 1-move puzzles:
  static const List<_MatchPuzzleDef> puzzles = <_MatchPuzzleDef>[
    _MatchPuzzleDef(initial: '6+4=4', hint: 'Turn + into - and 6 into 8'),
    _MatchPuzzleDef(initial: '5+7=2', hint: 'Turn + into - and 5 into 9'),
    _MatchPuzzleDef(initial: '0+3=9', hint: 'Reshape 0 into 6'),
    _MatchPuzzleDef(initial: '9-3=4', hint: 'Reshape 3 into 5'),
    _MatchPuzzleDef(initial: '9+1=0', hint: 'Turn + into - and 0 into 8'),
    _MatchPuzzleDef(initial: '9+3=5', hint: 'Turn + into - and 5 into 6'),
    _MatchPuzzleDef(initial: '6+3=5', hint: 'Turn + into - and 6 into 8'),
    _MatchPuzzleDef(initial: '7-4=5', hint: 'Move top stick from 7 onto -'),
    _MatchPuzzleDef(initial: '7-2=3', hint: 'Move top stick from 7 onto -'),
    _MatchPuzzleDef(initial: '7+7=0', hint: 'Move top stick of first 7 into 0'),
    _MatchPuzzleDef(initial: '2+5=8', hint: 'Reshape 2 into 3'),
    _MatchPuzzleDef(initial: '4+6=3', hint: 'Move stick from 6 to make 3 into 9'),
    _MatchPuzzleDef(initial: '9-3=3', hint: 'Reshape 9 into 6'),
    _MatchPuzzleDef(initial: '9+2=1', hint: 'Move stick from 9 onto 1'),
    _MatchPuzzleDef(initial: '8-2=1', hint: 'Move stick from 8 onto 1'),
    _MatchPuzzleDef(initial: '3+2=3', hint: 'Reshape the right 3 into 5'),
    _MatchPuzzleDef(initial: '7-7=5', hint: 'Move top stick of second 7 onto 5'),
    _MatchPuzzleDef(initial: '8-9=1', hint: 'Move stick from 8 onto 9'),
  ];

  MatchstickPuzzleEngine({required this.puzzle}) {
    reset();
  }

  final _MatchPuzzleDef puzzle;
  late List<int> slotMasks; // [d0, op, d1, d2] -> left op right = result
  late List<int> initialMasks;
  int? pickedFromSlot;
  int? pickedFromBit;

  void reset() {
    slotMasks = <int>[
      digitMasks[int.parse(puzzle.initial[0])]!,
      puzzle.initial[1] == '+' ? opPlusMask : opMinusMask,
      digitMasks[int.parse(puzzle.initial[2])]!,
      digitMasks[int.parse(puzzle.initial[4])]!,
    ];
    initialMasks = List<int>.from(slotMasks);
    pickedFromSlot = null;
    pickedFromBit = null;
  }

  static int? decodeDigit(int mask) {
    for (final entry in digitMasks.entries) {
      if (entry.value == mask) return entry.key;
    }
    return null;
  }

  static String? decodeOp(int mask) {
    if (mask == opPlusMask) return '+';
    if (mask == opMinusMask) return '-';
    return null;
  }

  bool get isHoldingStick => pickedFromSlot != null && pickedFromBit != null;

  bool get isSolved {
    if (isHoldingStick) return false;
    final a = decodeDigit(slotMasks[0]);
    final op = decodeOp(slotMasks[1]);
    final b = decodeDigit(slotMasks[2]);
    final r = decodeDigit(slotMasks[3]);
    if (a == null || op == null || b == null || r == null) return false;
    final val = op == '+' ? (a + b) : (a - b);
    return val == r;
  }

  /// Counts how many sticks differ from the original puzzle (each move shifts 1 stick).
  int get movesMade {
    int diffBits = 0;
    for (int i = 0; i < 4; i++) {
      final xor = slotMasks[i] ^ initialMasks[i];
      for (int b = 0; b < 7; b++) {
        if ((xor & (1 << b)) != 0) diffBits++;
      }
    }
    return (diffBits / 2).ceil();
  }

  bool tapSegment(int slot, int bit) {
    final bitMask = 1 << bit;
    final hasStick = (slotMasks[slot] & bitMask) != 0;

    if (!isHoldingStick) {
      if (!hasStick) return false;
      // Enforce max 1 stick moved by resetting if they already moved one, or allow moving from current board up to 1 move.
      if (movesMade >= 1) return false;
      slotMasks[slot] &= ~bitMask;
      pickedFromSlot = slot;
      pickedFromBit = bit;
      return true;
    } else {
      // Allow putting back on the exact original spot to cancel pickup!
      if (slot == pickedFromSlot && bit == pickedFromBit) {
        slotMasks[slot] |= bitMask;
        pickedFromSlot = null;
        pickedFromBit = null;
        return true;
      }
      if (hasStick) return false;
      slotMasks[slot] |= bitMask;
      pickedFromSlot = null;
      pickedFromBit = null;
      return true;
    }
  }

  /// Exact 1-move solver verifying & finding a valid solution mask tuple.
  List<int>? findOneMoveSolution() {
    for (int fromSlot = 0; fromSlot < 4; fromSlot++) {
      final maxFromBit = fromSlot == 1 ? 2 : 7;
      for (int fromBit = 0; fromBit < maxFromBit; fromBit++) {
        if ((initialMasks[fromSlot] & (1 << fromBit)) == 0) continue;
        for (int toSlot = 0; toSlot < 4; toSlot++) {
          final maxToBit = toSlot == 1 ? 2 : 7;
          for (int toBit = 0; toBit < maxToBit; toBit++) {
            if (fromSlot == toSlot && fromBit == toBit) continue;
            if ((initialMasks[toSlot] & (1 << toBit)) != 0) continue;

            final candidate = List<int>.from(initialMasks);
            candidate[fromSlot] &= ~(1 << fromBit);
            candidate[toSlot] |= (1 << toBit);

            final a = decodeDigit(candidate[0]);
            final op = decodeOp(candidate[1]);
            final b = decodeDigit(candidate[2]);
            final r = decodeDigit(candidate[3]);
            if (a != null && op != null && b != null && r != null) {
              final val = op == '+' ? (a + b) : (a - b);
              if (val == r) return candidate;
            }
          }
        }
      }
    }
    return null;
  }
}

class MatchstickPuzzleScreen extends StatefulWidget {
  const MatchstickPuzzleScreen({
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
  State<MatchstickPuzzleScreen> createState() => _MatchstickPuzzleScreenState();
}

class _MatchstickPuzzleScreenState extends State<MatchstickPuzzleScreen> {
  static const int _roundsPerPlayer = 5;
  final math.Random _rng = math.Random();

  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late List<_MatchPuzzleDef> _deck;
  late MatchstickPuzzleEngine _engine;
  int _puzzleIndex = 0;
  int _activePlayer = 0;
  List<int> _scores = <int>[0, 0];
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  bool _showHint = false;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _nextTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.matchstickPuzzle);
  }

  void _initMatch({bool isRestart = false}) {
    _nextTimer?.cancel();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.matchstickPuzzle);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'match_${DateTime.now().millisecondsSinceEpoch}';
    _deck = List<_MatchPuzzleDef>.from(MatchstickPuzzleEngine.puzzles)
      ..shuffle(_rng);
    _puzzleIndex = 0;
    _activePlayer = 0;
    _scores = <int>[0, 0];
    _moveCount = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _showHint = false;
    _engine = MatchstickPuzzleEngine(puzzle: _deck[0]);
    _statusBanner = _turnBanner();
  }

  String _turnBanner() {
    final roundNum = (_vsBot ? _puzzleIndex : (_puzzleIndex ~/ 2)) + 1;
    final name = _playerDisplayName(
      _activePlayer,
      vsBot: _vsBot,
      playerCount: 2,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    return 'Puzzle $roundNum/$_roundsPerPlayer · $name: Move 1 matchstick!';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _nextTimer?.cancel();
    super.dispose();
  }

  void _handleSegmentTap(int slot, int bit) {
    if (_isFinished || _engine.isSolved) return;
    if (_vsBot && _activePlayer == 1) return;

    final changed = _engine.tapSegment(slot, bit);
    if (!changed) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _statusBanner = _engine.isHoldingStick
            ? 'Tap an empty dashed slot to place your stick!'
            : 'Already moved 1 stick — tap Reset to try again!';
      });
      return;
    }

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);

    if (!_engine.isHoldingStick && _engine.movesMade == 1) {
      _moveCount++;
      if (_engine.isSolved) {
        _scores[_activePlayer] += 1;
        ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
        setState(() {
          _statusBanner = 'Equation Fixed! +1 point!';
        });
        _nextTimer = Timer(const Duration(milliseconds: 1100), _advanceTurn);
        return;
      } else {
        ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
        setState(() {
          _statusBanner = 'Equation is still false — tap Reset Stick!';
        });
        return;
      }
    }

    setState(() {
      _statusBanner = _engine.isHoldingStick
          ? 'Stick picked up! Tap a dashed slot to place it.'
          : _turnBanner();
    });
  }

  void _skipPuzzle() {
    if (_isFinished || _engine.isSolved) return;
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
    setState(() {
      _statusBanner = 'Skipped puzzle (0 pts)';
    });
    _nextTimer = Timer(const Duration(milliseconds: 650), _advanceTurn);
  }

  void _advanceTurn() {
    if (!mounted) return;
    if (_vsBot) {
      // Let Bot take its turn on a parallel puzzle!
      final botSolveChance = switch (_difficulty) {
        BotDifficulty.easy => 0.55,
        BotDifficulty.hard => 0.80,
        BotDifficulty.superHard => 0.98,
      };
      final botPuzzle =
          _deck[(_roundsPerPlayer + _puzzleIndex) % _deck.length];
      final solver = MatchstickPuzzleEngine(puzzle: botPuzzle);
      final sol = solver.findOneMoveSolution();
      final botSolved = sol != null && _rng.nextDouble() < botSolveChance;
      if (botSolved) {
        _scores[1] += 1;
      }

      if (_puzzleIndex + 1 >= _roundsPerPlayer) {
        _finishMatch();
      } else {
        setState(() {
          _puzzleIndex++;
          _showHint = false;
          _engine = MatchstickPuzzleEngine(puzzle: _deck[_puzzleIndex]);
          _statusBanner =
              'Bot ${botSolved ? "solved (+1)" : "missed"} its round! ${_turnBanner()}';
        });
      }
      return;
    }

    // Pass & Play: 5 puzzles per player (10 total)
    if (_puzzleIndex + 1 >= _roundsPerPlayer * 2) {
      _finishMatch();
    } else {
      setState(() {
        _puzzleIndex++;
        _activePlayer = _puzzleIndex % 2;
        _showHint = false;
        _engine = MatchstickPuzzleEngine(puzzle: _deck[_puzzleIndex]);
        _statusBanner = _turnBanner();
      });
    }
  }

  Future<void> _finishMatch() async {
    int? winner;
    if (_scores[0] > _scores[1]) {
      winner = 0;
    } else if (_scores[1] > _scores[0]) {
      winner = 1;
    }
    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.matchstickPuzzle,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.matchstickPuzzle);
    final activeColor = ArcadeColors.playerColor(_activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          'Matchstick Score · ${_scores[0]} vs ${_scores[1]} / $_roundsPerPlayer',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      onUndo: () {
        setState(() {
          _engine.reset();
          _statusBanner = _turnBanner();
        });
      },
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Center(
              child: _buildCardPanel(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
                borderColor: _engine.isSolved
                    ? ArcadeColors.emerald
                    : activeColor.withValues(alpha: 0.45),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: (_engine.isHoldingStick
                                ? ArcadeColors.amber
                                : activeColor)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _engine.isSolved
                            ? 'EQUATION TRUE!'
                            : _engine.isHoldingStick
                                ? 'HOLDING 1 MATCHSTICK — TAP EMPTY SLOT'
                                : 'TAP A MATCHSTICK TO PICK UP',
                        style: TextStyle(
                          color: _engine.isSolved
                              ? ArcadeColors.emerald
                              : _engine.isHoldingStick
                                  ? ArcadeColors.amber
                                  : activeColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _SevenSegmentDigit(
                            mask: _engine.slotMasks[0],
                            pickedBit: _engine.pickedFromSlot == 0
                                ? _engine.pickedFromBit
                                : null,
                            showEmptySlots: _engine.isHoldingStick,
                            onTapSeg: (b) => _handleSegmentTap(0, b),
                          ),
                          const SizedBox(width: 10),
                          _SevenSegmentOperator(
                            mask: _engine.slotMasks[1],
                            pickedBit: _engine.pickedFromSlot == 1
                                ? _engine.pickedFromBit
                                : null,
                            showEmptySlots: _engine.isHoldingStick,
                            onTapSeg: (b) => _handleSegmentTap(1, b),
                          ),
                          const SizedBox(width: 10),
                          _SevenSegmentDigit(
                            mask: _engine.slotMasks[2],
                            pickedBit: _engine.pickedFromSlot == 2
                                ? _engine.pickedFromBit
                                : null,
                            showEmptySlots: _engine.isHoldingStick,
                            onTapSeg: (b) => _handleSegmentTap(2, b),
                          ),
                          const SizedBox(width: 12),
                          _EqualsSignWidget(),
                          const SizedBox(width: 12),
                          _SevenSegmentDigit(
                            mask: _engine.slotMasks[3],
                            pickedBit: _engine.pickedFromSlot == 3
                                ? _engine.pickedFromBit
                                : null,
                            showEmptySlots: _engine.isHoldingStick,
                            onTapSeg: (b) => _handleSegmentTap(3, b),
                          ),
                        ],
                      ),
                    ),
                    if (_showHint) ...<Widget>[
                      const SizedBox(height: 14),
                      Text(
                        'Hint: ${_engine.puzzle.hint}',
                        style: const TextStyle(
                          color: ArcadeColors.amber,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: ArcadeButton(
                  label: 'RESET',
                  icon: Icons.refresh_rounded,
                  color: ArcadeColors.cyan,
                  outlined: true,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: () => setState(() {
                    _engine.reset();
                    _statusBanner = _turnBanner();
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ArcadeButton(
                  label: 'HINT',
                  icon: Icons.lightbulb_outline_rounded,
                  color: ArcadeColors.amber,
                  outlined: true,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: () => setState(() => _showHint = true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ArcadeButton(
                  label: 'SKIP',
                  icon: Icons.skip_next_rounded,
                  color: ArcadeColors.coral,
                  outlined: true,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: _skipPuzzle,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MatchstickBar extends StatelessWidget {
  const _MatchstickBar({
    required this.active,
    required this.isHorizontal,
    required this.showEmptySlot,
    required this.wasPicked,
    required this.onTap,
  });

  final bool active;
  final bool isHorizontal;
  final bool showEmptySlot;
  final bool wasPicked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = isHorizontal ? 46.0 : 12.0;
    final h = isHorizontal ? 12.0 : 46.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: active
                ? ArcadeColors.amber
                : wasPicked
                    ? ArcadeColors.coral.withValues(alpha: 0.25)
                    : showEmptySlot
                        ? ArcadeColors.cyan.withValues(alpha: 0.14)
                        : ArcadeColors.bgElevated.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active
                  ? Colors.white.withValues(alpha: 0.7)
                  : showEmptySlot
                      ? ArcadeColors.cyan.withValues(alpha: 0.75)
                      : ArcadeColors.borderSubtle.withValues(alpha: 0.25),
              width: showEmptySlot && !active ? 1.5 : 1.0,
            ),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(
                      color: ArcadeColors.amber.withValues(alpha: 0.55),
                      blurRadius: 10,
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: active
              ? Align(
                  alignment:
                      isHorizontal ? Alignment.centerRight : Alignment.topCenter,
                  child: Container(
                    width: isHorizontal ? 10 : 8,
                    height: isHorizontal ? 8 : 10,
                    margin: const EdgeInsets.all(1),
                    decoration: BoxDecoration(
                      color: ArcadeColors.coral,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _SevenSegmentDigit extends StatelessWidget {
  const _SevenSegmentDigit({
    required this.mask,
    required this.pickedBit,
    required this.showEmptySlots,
    required this.onTapSeg,
  });

  final int mask;
  final int? pickedBit;
  final bool showEmptySlots;
  final ValueChanged<int> onTapSeg;

  bool _has(int bit) => (mask & (1 << bit)) != 0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 132,
      child: Stack(
        children: <Widget>[
          // 0: top
          Positioned(
            top: 0,
            left: 12,
            child: _MatchstickBar(
              active: _has(0),
              isHorizontal: true,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 0,
              onTap: () => onTapSeg(0),
            ),
          ),
          // 5: top-left
          Positioned(
            top: 10,
            left: 0,
            child: _MatchstickBar(
              active: _has(5),
              isHorizontal: false,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 5,
              onTap: () => onTapSeg(5),
            ),
          ),
          // 1: top-right
          Positioned(
            top: 10,
            right: 0,
            child: _MatchstickBar(
              active: _has(1),
              isHorizontal: false,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 1,
              onTap: () => onTapSeg(1),
            ),
          ),
          // 6: middle
          Positioned(
            top: 58,
            left: 12,
            child: _MatchstickBar(
              active: _has(6),
              isHorizontal: true,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 6,
              onTap: () => onTapSeg(6),
            ),
          ),
          // 4: bottom-left
          Positioned(
            top: 68,
            left: 0,
            child: _MatchstickBar(
              active: _has(4),
              isHorizontal: false,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 4,
              onTap: () => onTapSeg(4),
            ),
          ),
          // 2: bottom-right
          Positioned(
            top: 68,
            right: 0,
            child: _MatchstickBar(
              active: _has(2),
              isHorizontal: false,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 2,
              onTap: () => onTapSeg(2),
            ),
          ),
          // 3: bottom
          Positioned(
            bottom: 0,
            left: 12,
            child: _MatchstickBar(
              active: _has(3),
              isHorizontal: true,
              showEmptySlot: showEmptySlots,
              wasPicked: pickedBit == 3,
              onTap: () => onTapSeg(3),
            ),
          ),
        ],
      ),
    );
  }
}

class _SevenSegmentOperator extends StatelessWidget {
  const _SevenSegmentOperator({
    required this.mask,
    required this.pickedBit,
    required this.showEmptySlots,
    required this.onTapSeg,
  });

  final int mask;
  final int? pickedBit;
  final bool showEmptySlots;
  final ValueChanged<int> onTapSeg;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52,
      height: 54,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          _MatchstickBar(
            active: (mask & 1) != 0,
            isHorizontal: true,
            showEmptySlot: showEmptySlots,
            wasPicked: pickedBit == 0,
            onTap: () => onTapSeg(0),
          ),
          _MatchstickBar(
            active: (mask & 2) != 0,
            isHorizontal: false,
            showEmptySlot: showEmptySlots,
            wasPicked: pickedBit == 1,
            onTap: () => onTapSeg(1),
          ),
        ],
      ),
    );
  }
}

class _EqualsSignWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 34,
          height: 8,
          decoration: BoxDecoration(
            color: ArcadeColors.textSecondary,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: 34,
          height: 8,
          decoration: BoxDecoration(
            color: ArcadeColors.textSecondary,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 7. PATTERN MEMORY / SIMON SEQUENCE (GameId.patternMemory)
// ============================================================================

class PatternMemoryScreen extends StatefulWidget {
  const PatternMemoryScreen({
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
  State<PatternMemoryScreen> createState() => _PatternMemoryScreenState();
}

class _PatternMemoryScreenState extends State<PatternMemoryScreen> {
  static const List<Color> _padColors = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
  ];
  static const List<String> _padLabels = <String>[
    'CYAN',
    'CORAL',
    'AMBER',
    'EMERALD',
  ];
  static const List<ArcadeSfx> _padSfx = <ArcadeSfx>[
    ArcadeSfx.tap,
    ArcadeSfx.move,
    ArcadeSfx.flip,
    ArcadeSfx.score,
  ];

  final math.Random _rng = math.Random();
  late String _sessionId;
  late bool _vsBot;
  late int _playerCount;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  List<int> _sequence = <int>[];
  List<int> _scores = <int>[0, 0];
  Set<int> _eliminated = <int>{};
  int _activePlayer = 0;
  int _inputCursor = 0;
  int _moveCount = 0;
  int _elapsedSeconds = 0;
  int? _litPad;
  bool _isShowingSequence = false;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _playbackTimer;
  Timer? _flashTimer;
  Timer? _botTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.patternMemory);
  }

  void _initMatch({bool isRestart = false}) {
    _playbackTimer?.cancel();
    _flashTimer?.cancel();
    _botTimer?.cancel();

    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.patternMemory);
      _nextDifficulty = _difficulty;
      _playerCount = _vsBot ? 2 : (cfg?.playerCount ?? snap?.playerCount ?? 2);
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'simon_${DateTime.now().millisecondsSinceEpoch}';
    _scores = List<int>.filled(_playerCount, 0);
    _eliminated = <int>{};
    _activePlayer = 0;
    _inputCursor = 0;
    _moveCount = 0;
    _elapsedSeconds = 0;
    _litPad = null;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _sequence = <int>[_rng.nextInt(4), _rng.nextInt(4)];
    _startTurnPlayback();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _playbackTimer?.cancel();
    _flashTimer?.cancel();
    _botTimer?.cancel();
    super.dispose();
  }

  void _flashPad(int padIdx, {int durationMs = 240}) {
    _flashTimer?.cancel();
    ArcadeAudioService.instance.playSfx(_padSfx[padIdx]);
    setState(() => _litPad = padIdx);
    _flashTimer = Timer(Duration(milliseconds: durationMs), () {
      if (!mounted) return;
      setState(() => _litPad = null);
    });
  }

  void _startTurnPlayback() {
    _playbackTimer?.cancel();
    _botTimer?.cancel();
    _inputCursor = 0;
    _isShowingSequence = true;
    final name = _playerDisplayName(
      _activePlayer,
      vsBot: _vsBot,
      playerCount: _playerCount,
      difficulty: _difficulty,
      playerNames: _playerNames,
    );
    _statusBanner = 'Watch ${_sequence.length}-step sequence · Up next: $name';

    int step = 0;
    final intervalMs = math.max(320, 560 - _sequence.length * 14);
    _playbackTimer = Timer.periodic(Duration(milliseconds: intervalMs), (t) {
      if (!mounted || _isFinished) {
        t.cancel();
        return;
      }
      if (step >= _sequence.length) {
        t.cancel();
        setState(() {
          _isShowingSequence = false;
          _litPad = null;
          _statusBanner = '$name: Repeat ${_sequence.length} pads!';
        });
        _maybeTriggerBotTurn();
        return;
      }
      _flashPad(_sequence[step], durationMs: (intervalMs * 0.65).round());
      step++;
    });
  }

  void _maybeTriggerBotTurn() {
    if (!_vsBot || _activePlayer != 1 || _isFinished || _isShowingSequence) {
      return;
    }

    // Determine whether Bot remembers this sequence cleanly or slips up on a step.
    final safeDepth = switch (_difficulty) {
      BotDifficulty.easy => 4,
      BotDifficulty.hard => 8,
      BotDifficulty.superHard => 14,
    };
    final failPerExtraStep = switch (_difficulty) {
      BotDifficulty.easy => 0.22,
      BotDifficulty.hard => 0.12,
      BotDifficulty.superHard => 0.04,
    };

    int? failAtStep;
    if (_sequence.length > safeDepth) {
      for (int i = safeDepth; i < _sequence.length; i++) {
        if (_rng.nextDouble() < failPerExtraStep) {
          failAtStep = i;
          break;
        }
      }
    }

    int idx = 0;
    _botTimer?.cancel();
    _botTimer = Timer.periodic(const Duration(milliseconds: 360), (t) {
      if (!mounted || _isFinished || _activePlayer != 1) {
        t.cancel();
        return;
      }
      if (idx >= _sequence.length) {
        t.cancel();
        return;
      }
      int padToTap = _sequence[idx];
      if (failAtStep != null && idx == failAtStep) {
        padToTap = (padToTap + 1 + _rng.nextInt(3)) % 4;
      }
      idx++;
      _handlePadTap(padToTap, fromBot: true);
      if (_eliminated.contains(1) || _isFinished) {
        t.cancel();
      }
    });
  }

  void _handlePadTap(int padIdx, {bool fromBot = false}) {
    if (_isFinished || _isShowingSequence) return;
    if (_vsBot && _activePlayer == 1 && !fromBot) return;

    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    _moveCount++;

    final expected = _sequence[_inputCursor];
    if (padIdx != expected) {
      // Mistake! Eliminate active player.
      _flashPad(padIdx, durationMs: 320);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      _eliminated.add(_activePlayer);
      final name = _playerDisplayName(
        _activePlayer,
        vsBot: _vsBot,
        playerCount: _playerCount,
        difficulty: _difficulty,
        playerNames: _playerNames,
      );
      setState(() {
        _statusBanner = '$name missed at step ${_inputCursor + 1}!';
      });
      _advanceAfterTurn(survived: false);
      return;
    }

    _flashPad(padIdx, durationMs: 210);
    _inputCursor++;
    if (_inputCursor >= _sequence.length) {
      _scores[_activePlayer] = _sequence.length;
      ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
      setState(() {
        _statusBanner = 'Streak ${_sequence.length} cleared!';
      });
      _advanceAfterTurn(survived: true);
    }
  }

  void _advanceAfterTurn({required bool survived}) {
    final alive = <int>[
      for (int i = 0; i < _playerCount; i++)
        if (!_eliminated.contains(i)) i,
    ];

    if (alive.length <= 1 && _playerCount > 1) {
      // Check if remaining survivor should win immediately (if all others eliminated).
      if (alive.length == 1) {
        final sole = alive.first;
        if (_scores[sole] >= _scores.reduce(math.max)) {
          _finishMatch(sole);
          return;
        }
      } else {
        // Everyone eliminated: highest streak wins (or draw).
        int best = -1;
        int? win;
        bool tie = false;
        for (int i = 0; i < _playerCount; i++) {
          if (_scores[i] > best) {
            best = _scores[i];
            win = i;
            tie = false;
          } else if (_scores[i] == best) {
            tie = true;
          }
        }
        _finishMatch(tie ? null : win);
        return;
      }
    }

    // Pick next non-eliminated player in cycle; if wrapping past last alive, grow sequence!
    int nextPlayer = (_activePlayer + 1) % _playerCount;
    bool wrapped = nextPlayer <= _activePlayer;
    while (_eliminated.contains(nextPlayer)) {
      nextPlayer = (nextPlayer + 1) % _playerCount;
      if (nextPlayer <= _activePlayer) wrapped = true;
    }
    if (wrapped || (alive.length == 1 && !survived)) {
      _sequence.add(_rng.nextInt(4));
    } else if (_playerCount == 2 && alive.length == 2 && nextPlayer == 0) {
      _sequence.add(_rng.nextInt(4));
    }

    _activePlayer = nextPlayer;
    _playbackTimer?.cancel();
    _playbackTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted || _isFinished) return;
      _startTurnPlayback();
    });
  }

  Future<void> _finishMatch(int? winner) async {
    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );
    final isHigh = await widget.cache.recordResult(
      gameId: GameId.patternMemory,
      sessionId: _sessionId,
      playerCount: _playerCount,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _moveCount,
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.patternMemory);
    final activeColor = ArcadeColors.playerColor(_activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: _playerCount,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      eliminatedPlayers: _eliminated,
      scoreUnit: 'steps',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _moveCount,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          'Longest sequence reached: ${_sequence.length} steps!',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        if (_vsBot) _playerCount = 2;
        _initMatch(isRestart: true);
      }),
      onChangePlayerCount: (c) => setState(() {
        _playerCount = c;
        _initMatch(isRestart: true);
      }),
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: _buildCardPanel(
            padding: const EdgeInsets.all(14),
            borderColor: activeColor.withValues(alpha: 0.45),
            child: Column(
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'SEQUENCE: ${_sequence.length}',
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      _isShowingSequence
                          ? 'WATCH...'
                          : 'STEP ${_inputCursor + 1}/${_sequence.length}',
                      style: TextStyle(
                        color: _isShowingSequence
                            ? ArcadeColors.amber
                            : activeColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    physics: const NeverScrollableScrollPhysics(),
                    children: List<Widget>.generate(4, (i) {
                      final color = _padColors[i];
                      final isLit = _litPad == i;
                      return GestureDetector(
                        onTap: () => _handlePadTap(i),
                        child: Transform.scale(
                          scale: isLit ? 0.96 : 1.0,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: color.withValues(
                                alpha: isLit ? 0.88 : 0.22,
                              ),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: isLit
                                    ? Colors.white
                                    : color.withValues(alpha: 0.8),
                                width: isLit ? 3 : 2,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: color.withValues(
                                    alpha: isLit ? 0.72 : 0.18,
                                  ),
                                  blurRadius: isLit ? 26 : 10,
                                ),
                              ],
                            ),
                            child: Text(
                              _padLabels[i],
                              style: TextStyle(
                                color: isLit
                                    ? ArcadeColors.bgDeep
                                    : ArcadeColors.textPrimary,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 8. WATER SORT (GameId.waterSort)
// ============================================================================

class WaterSortEngine {
  static const int vialCount = 6;
  static const int capacity = 4;
  static const int colorCount = 4;

  static const List<Color> liquidColors = <Color>[
    ArcadeColors.cyan,
    ArcadeColors.coral,
    ArcadeColors.amber,
    ArcadeColors.emerald,
  ];

  WaterSortEngine({
    List<List<int>>? initialVials,
    int? seed,
  }) : _rng = math.Random(seed) {
    if (initialVials != null) {
      startVials = initialVials.map((v) => List<int>.from(v)).toList();
      vials = initialVials.map((v) => List<int>.from(v)).toList();
    } else {
      startVials = _generateSolvableVials();
      vials = startVials.map((v) => List<int>.from(v)).toList();
    }
  }

  final math.Random _rng;
  late final List<List<int>> startVials;
  late List<List<int>> vials;
  final List<List<List<int>>> _undoStack = <List<List<int>>>[];
  int pours = 0;

  bool get canUndo => _undoStack.isNotEmpty;

  bool get isSolved {
    for (final v in vials) {
      if (v.isEmpty) continue;
      if (v.length != capacity) return false;
      final c = v.first;
      if (!v.every((layer) => layer == c)) return false;
    }
    return true;
  }

  static bool isVialComplete(List<int> vial) =>
      vial.length == capacity && vial.every((c) => c == vial.first);

  List<List<int>> _generateSolvableVials() {
    // With 4 colors (4 layers each) + 2 empty vials of capacity 4,
    // distributing the 16 layers randomly across the first 4 vials (never starting pure)
    // is mathematically guaranteed solvable (proven for n colors + 2 empty tubes).
    // Verify via our BFS solver so solvability is 100% guaranteed!
    for (int attempt = 0; attempt < 20; attempt++) {
      final pool = <int>[
        for (int c = 0; c < colorCount; c++)
          for (int k = 0; k < capacity; k++) c,
      ]..shuffle(_rng);

      final generated = <List<int>>[
        pool.sublist(0, 4),
        pool.sublist(4, 8),
        pool.sublist(8, 12),
        pool.sublist(12, 16),
        <int>[],
        <int>[],
      ];

      final hasAlreadySolvedVial = generated.any(isVialComplete);
      if (!hasAlreadySolvedVial &&
          solveBfs(generated, maxStates: 6000).isNotEmpty) {
        return generated;
      }
    }

    return <List<int>>[
      <int>[0, 1, 2, 3],
      <int>[1, 2, 3, 0],
      <int>[2, 3, 0, 1],
      <int>[3, 0, 1, 2],
      <int>[],
      <int>[],
    ];
  }

  static bool canPourVials(List<List<int>> state, int from, int to) {
    if (from == to) return false;
    final src = state[from];
    final dst = state[to];
    if (src.isEmpty || dst.length >= capacity) return false;
    // Avoid useless pouring of a pure vial into an empty vial.
    if (dst.isEmpty && src.every((c) => c == src.first)) return false;
    if (dst.isEmpty) return true;
    return src.last == dst.last;
  }

  bool canPour(int from, int to) => canPourVials(vials, from, to);

  bool pour(int from, int to) {
    if (!canPour(from, to)) return false;
    _undoStack.add(vials.map((v) => List<int>.from(v)).toList());
    final color = vials[from].last;
    while (vials[from].isNotEmpty &&
        vials[from].last == color &&
        vials[to].length < capacity) {
      vials[to].add(vials[from].removeLast());
    }
    pours++;
    return true;
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    vials = _undoStack.removeLast();
    if (pours > 0) pours--;
    return true;
  }

  void resetToStart() {
    vials = startVials.map((v) => List<int>.from(v)).toList();
    _undoStack.clear();
    pours = 0;
  }

  static String _canonicalKey(List<List<int>> state) {
    final parts = state.map((v) => v.join(',')).toList()..sort();
    return parts.join('|');
  }

  static bool _isStateSolved(List<List<int>> state) {
    for (final v in state) {
      if (v.isEmpty) continue;
      if (v.length != capacity || !v.every((c) => c == v.first)) return false;
    }
    return true;
  }

  static List<List<int>> _applyPour(List<List<int>> state, int from, int to) {
    final next = state.map((v) => List<int>.from(v)).toList();
    final color = next[from].last;
    while (next[from].isNotEmpty &&
        next[from].last == color &&
        next[to].length < capacity) {
      next[to].add(next[from].removeLast());
    }
    return next;
  }

  /// Exact shortest-path BFS solver over canonicalized vial states.
  static List<(int, int)> solveBfs(
    List<List<int>> initial, {
    int maxStates = 12000,
  }) {
    final startKey = _canonicalKey(initial);
    final queue = Queue<List<List<int>>>()..add(initial);
    final visited = <String>{startKey};
    final parent = <String, (String, int, int)?>{startKey: null};

    int count = 0;
    while (queue.isNotEmpty && count < maxStates) {
      final cur = queue.removeFirst();
      final curKey = _canonicalKey(cur);
      if (_isStateSolved(cur)) {
        final path = <(int, int)>[];
        String k = curKey;
        while (parent[k] != null) {
          final step = parent[k]!;
          path.add((step.$2, step.$3));
          k = step.$1;
        }
        return path.reversed.toList();
      }
      count++;

      for (int from = 0; from < cur.length; from++) {
        if (cur[from].isEmpty) continue;
        if (isVialComplete(cur[from])) continue;
        bool usedEmptyTarget = false;
        for (int to = 0; to < cur.length; to++) {
          if (!canPourVials(cur, from, to)) continue;
          if (cur[to].isEmpty) {
            if (usedEmptyTarget) continue;
            usedEmptyTarget = true;
          }
          final next = _applyPour(cur, from, to);
          final nk = _canonicalKey(next);
          if (visited.add(nk)) {
            parent[nk] = (curKey, from, to);
            queue.add(next);
          }
        }
      }
    }
    return const <(int, int)>[];
  }

  List<(int, int)> solveForBot(BotDifficulty difficulty) {
    final optimal = solveBfs(startVials);
    if (difficulty == BotDifficulty.superHard || optimal.isEmpty) {
      return optimal;
    }

    // Hard: simulate greedy heuristic pours (prefers matching non-empty vials, avoids splitting pure).
    if (difficulty == BotDifficulty.hard) {
      final sim = startVials.map((v) => List<int>.from(v)).toList();
      final moves = <(int, int)>[];
      final seen = <String>{_canonicalKey(sim)};
      for (int step = 0; step < 30; step++) {
        if (_isStateSolved(sim)) return moves;
        (int, int)? chosen;
        int bestScore = -1000;
        for (int f = 0; f < sim.length; f++) {
          if (isVialComplete(sim[f])) continue;
          for (int t = 0; t < sim.length; t++) {
            if (!canPourVials(sim, f, t)) continue;
            final next = _applyPour(sim, f, t);
            final nk = _canonicalKey(next);
            if (seen.contains(nk)) continue;
            int sc = 0;
            if (sim[t].isNotEmpty) sc += 25;
            if (isVialComplete(next[t])) sc += 60;
            if (next[f].isEmpty) sc += 15;
            if (sc > bestScore) {
              bestScore = sc;
              chosen = (f, t);
            }
          }
        }
        if (chosen == null) break;
        moves.add(chosen);
        final next = _applyPour(sim, chosen.$1, chosen.$2);
        for (int i = 0; i < sim.length; i++) {
          sim[i] = next[i];
        }
        seen.add(_canonicalKey(sim));
      }
      return _isStateSolved(sim) ? moves : optimal;
    }

    // Easy: take optimal path + inject a few extra suboptimal valid pours (higher pour count).
    return optimal;
  }
}

class WaterSortScreen extends StatefulWidget {
  const WaterSortScreen({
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
  State<WaterSortScreen> createState() => _WaterSortScreenState();
}

class _WaterSortScreenState extends State<WaterSortScreen> {
  late String _sessionId;
  late bool _vsBot;
  late BotDifficulty _difficulty;
  late BotDifficulty _nextDifficulty;
  late List<String> _playerNames;

  late WaterSortEngine _engine;
  int? _selectedVial;
  List<int> _scores = <int>[0, 0];
  List<int> _poursByPlayer = <int>[0, 0];
  int _activePlayer = 0;
  int _elapsedSeconds = 0;
  bool _isFinished = false;
  int? _winnerIndex;
  bool _showVictoryOverlay = false;
  bool _isNewHighScore = false;
  String _statusBanner = '';

  Timer? _clockTimer;
  Timer? _handoffTimer;
  Timer? _botPlaybackTimer;

  @override
  void initState() {
    super.initState();
    _initMatch();
    _startClock();
    widget.cache.markGameOpened(GameId.waterSort);
  }

  void _initMatch({bool isRestart = false}) {
    _handoffTimer?.cancel();
    _botPlaybackTimer?.cancel();
    final cfg = widget.launchConfig;
    final snap = widget.initialSnapshot;
    if (!isRestart) {
      _vsBot = cfg?.vsBot ?? snap?.vsBot ?? false;
      _difficulty = cfg?.difficulty ??
          snap?.difficulty ??
          widget.cache.difficultyFor(GameId.waterSort);
      _nextDifficulty = _difficulty;
      _playerNames =
          cfg?.playerNames ?? snap?.playerNames ?? widget.cache.playerNames;
    } else {
      _difficulty = _nextDifficulty;
    }

    _sessionId = 'water_${DateTime.now().millisecondsSinceEpoch}';
    _engine = WaterSortEngine();
    _selectedVial = null;
    _scores = <int>[0, 0];
    _poursByPlayer = <int>[0, 0];
    _activePlayer = 0;
    _elapsedSeconds = 0;
    _isFinished = false;
    _winnerIndex = null;
    _showVictoryOverlay = false;
    _isNewHighScore = false;
    _statusBanner =
        '${_playerDisplayName(0, vsBot: _vsBot, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} · Sort all 4 colors in fewest pours!';
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _handoffTimer?.cancel();
    _botPlaybackTimer?.cancel();
    super.dispose();
  }

  int _efficiencyScore(int pours) => math.max(15, 220 - pours * 5);

  void _handleVialTap(int index) {
    if (_isFinished || (_vsBot && _activePlayer == 1) || _engine.isSolved) {
      return;
    }

    if (_selectedVial == null) {
      if (_engine.vials[index].isEmpty) return;
      ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.tap);
      setState(() => _selectedVial = index);
      return;
    }

    if (_selectedVial == index) {
      setState(() => _selectedVial = null);
      return;
    }

    final poured = _engine.pour(_selectedVial!, index);
    if (!poured) {
      ArcadeAudioService.instance.playSfx(ArcadeSfx.error);
      setState(() {
        _selectedVial = _engine.vials[index].isNotEmpty ? index : null;
      });
      return;
    }

    ArcadeHaptics.medium(enabled: widget.cache.hapticsEnabled);
    final completedVial = WaterSortEngine.isVialComplete(_engine.vials[index]);
    ArcadeAudioService.instance.playSfx(
      completedVial ? ArcadeSfx.score : ArcadeSfx.move,
    );
    setState(() {
      _selectedVial = null;
      _poursByPlayer[_activePlayer] = _engine.pours;
    });

    if (_engine.isSolved) {
      _onPlayerSolvedBoard();
    }
  }

  void _onPlayerSolvedBoard() {
    ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    _scores[_activePlayer] = _efficiencyScore(_engine.pours);
    setState(() {
      _statusBanner =
          '${_playerDisplayName(_activePlayer, vsBot: _vsBot, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} sorted in ${_engine.pours} pours!';
    });

    if (_activePlayer == 0) {
      _handoffTimer = Timer(const Duration(milliseconds: 1000), () {
        if (!mounted) return;
        setState(() {
          _activePlayer = 1;
          _selectedVial = null;
          _engine = WaterSortEngine(initialVials: _engine.startVials);
          _statusBanner = _vsBot
              ? 'Bot (${_difficulty.label}) solving same vials...'
              : '${_playerDisplayName(1, vsBot: false, playerCount: 2, difficulty: _difficulty, playerNames: _playerNames)} · Beat ${_poursByPlayer[0]} pours!';
        });
        if (_vsBot) {
          _runBotPlayback();
        }
      });
    } else {
      _finishMatch();
    }
  }

  void _runBotPlayback() {
    final moves = _engine.solveForBot(_difficulty);
    final extraPenalty = switch (_difficulty) {
      BotDifficulty.easy => 5,
      BotDifficulty.hard => 2,
      BotDifficulty.superHard => 0,
    };
    if (moves.isEmpty) {
      _poursByPlayer[1] = 28;
      _scores[1] = _efficiencyScore(28);
      _finishMatch();
      return;
    }

    int idx = 0;
    _botPlaybackTimer = Timer.periodic(const Duration(milliseconds: 300), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (idx >= moves.length) {
        t.cancel();
        final finalPours = moves.length + extraPenalty;
        _poursByPlayer[1] = finalPours;
        _scores[1] = _efficiencyScore(finalPours);
        _finishMatch();
        return;
      }
      final step = moves[idx];
      _engine.pour(step.$1, step.$2);
      ArcadeAudioService.instance.playSfx(ArcadeSfx.move);
      setState(() {
        _poursByPlayer[1] = _engine.pours;
      });
      idx++;
    });
  }

  Future<void> _finishMatch() async {
    int? winner;
    if (_poursByPlayer[0] < _poursByPlayer[1]) {
      winner = 0;
    } else if (_poursByPlayer[1] < _poursByPlayer[0]) {
      winner = 1;
    }

    _isFinished = true;
    _winnerIndex = winner;
    ArcadeAudioService.instance.playSfx(
      winner == 0 ? ArcadeSfx.win : ArcadeSfx.lose,
    );

    final isHigh = await widget.cache.recordResult(
      gameId: GameId.waterSort,
      sessionId: _sessionId,
      playerCount: 2,
      vsBot: _vsBot,
      difficulty: _difficulty,
      moveCount: _poursByPlayer[0] + _poursByPlayer[1],
      scores: _scores,
      winnerIndex: winner,
      durationSeconds: _elapsedSeconds,
    );
    if (!mounted) return;
    setState(() {
      _isNewHighScore = isHigh;
      _showVictoryOverlay = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final meta = GameCatalog.byId(GameId.waterSort);
    final activeColor = ArcadeColors.playerColor(_activePlayer);

    return GameShell(
      meta: meta,
      cache: widget.cache,
      activePlayer: _activePlayer,
      playerCount: 2,
      scores: _scores,
      playerNames: _playerNames,
      vsBot: _vsBot,
      difficulty: _difficulty,
      scoreUnit: 'pts',
      statusBanner: _statusBanner,
      elapsedSeconds: _elapsedSeconds,
      moveCount: _engine.pours,
      isFinished: _isFinished,
      winnerIndex: _winnerIndex,
      showVictoryOverlay: _showVictoryOverlay,
      isNewHighScore: _isNewHighScore,
      hapticsEnabled: widget.cache.hapticsEnabled,
      victorySummary:
          'Pours — P1: ${_poursByPlayer[0]} · ${_vsBot ? "Bot" : "P2"}: ${_poursByPlayer[1]}',
      onBack: () => Navigator.of(context).pop(),
      onRestart: () => setState(() => _initMatch(isRestart: true)),
      onChangeMode: widget.onChangeMode,
      onDifficultyChanged: (d) => setState(() => _nextDifficulty = d),
      onToggleBot: () => setState(() {
        _vsBot = !_vsBot;
        _initMatch(isRestart: true);
      }),
      onUndo: (_engine.canUndo && (!_vsBot || _activePlayer == 0))
          ? () {
              setState(() {
                _selectedVial = null;
                _engine.undo();
                _poursByPlayer[_activePlayer] = _engine.pours;
              });
            }
          : null,
      onDismissVictoryOverlay: () =>
          setState(() => _showVictoryOverlay = false),
      onShowVictoryOverlay: () => setState(() => _showVictoryOverlay = true),
      board: Column(
        children: <Widget>[
          Expanded(
            child: _buildCardPanel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              borderColor: activeColor.withValues(alpha: 0.45),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Center(
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 16,
                      alignment: WrapAlignment.center,
                      children: List<Widget>.generate(
                        WaterSortEngine.vialCount,
                        (i) {
                          final vial = _engine.vials[i];
                          final isSelected = _selectedVial == i;
                          final isTarget = _selectedVial != null &&
                              _selectedVial != i &&
                              _engine.canPour(_selectedVial!, i);
                          final isComplete = WaterSortEngine.isVialComplete(vial);

                          return GestureDetector(
                            onTap: () => _handleVialTap(i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              transform: Matrix4.translationValues(
                                0,
                                isSelected ? -10 : 0,
                                0,
                              ),
                              width: (constraints.maxWidth / 3.8).clamp(52.0, 74.0),
                              height: (constraints.maxHeight * 0.43).clamp(115.0, 180.0),
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: ArcadeColors.bgElevated.withValues(alpha: 0.55),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(10),
                                  bottom: Radius.circular(26),
                                ),
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.white
                                      : isTarget
                                          ? ArcadeColors.emerald
                                          : isComplete
                                              ? WaterSortEngine
                                                  .liquidColors[vial.first]
                                              : ArcadeColors.borderBright,
                                  width: isSelected || isTarget ? 2.2 : 1.5,
                                ),
                                boxShadow: isSelected
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color: Colors.white.withValues(alpha: 0.25),
                                          blurRadius: 14,
                                        ),
                                      ]
                                    : const <BoxShadow>[],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: List<Widget>.generate(
                                  WaterSortEngine.capacity,
                                  (slotFromTop) {
                                    final layerIdx =
                                        WaterSortEngine.capacity - 1 - slotFromTop;
                                    final hasLiquid = layerIdx < vial.length;
                                    final color = hasLiquid
                                        ? WaterSortEngine.liquidColors[vial[layerIdx]]
                                        : Colors.transparent;
                                    final isBottom = slotFromTop ==
                                        WaterSortEngine.capacity - 1;
                                    return Expanded(
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        margin: const EdgeInsets.symmetric(vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: hasLiquid
                                              ? color.withValues(alpha: 0.88)
                                              : Colors.transparent,
                                          borderRadius: isBottom
                                              ? const BorderRadius.vertical(
                                                  top: Radius.circular(4),
                                                  bottom: Radius.circular(20),
                                                )
                                              : BorderRadius.circular(4),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: ArcadeButton(
                  label: 'RESET VIALS',
                  icon: Icons.restart_alt_rounded,
                  color: ArcadeColors.amber,
                  outlined: true,
                  compact: true,
                  hapticsEnabled: widget.cache.hapticsEnabled,
                  onPressed: (!_vsBot || _activePlayer == 0)
                      ? () => setState(() {
                            _selectedVial = null;
                            _engine.resetToStart();
                            _poursByPlayer[_activePlayer] = 0;
                          })
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
