import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../audio/arcade_audio_service.dart';
import '../models/game_meta.dart';

/// Rendering/animation quality preference across low-end and high-end devices.
enum PerformanceTier {
  auto('auto', 'Auto', 'Balanced effects & battery'),
  high('high', 'Ultra', 'Full glass blurs & ambient glows'),
  lite('lite', 'Lite', 'Static backgrounds for smooth FPS');

  const PerformanceTier(this.storageKey, this.label, this.description);
  final String storageKey;
  final String label;
  final String description;

  static PerformanceTier fromStorageKey(String? key) {
    for (final v in PerformanceTier.values) {
      if (v.storageKey == key) return v;
    }
    return PerformanceTier.auto;
  }
}

/// Offline achievement badge earned from player progress.
class CybusAchievement {
  const CybusAchievement({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.iconCode,
    required this.progress,
    required this.target,
  });

  final String id;
  final String title;
  final String subtitle;
  final int iconCode;
  final int progress;
  final int target;

  bool get unlocked => progress >= target;
}

/// Per-game persistent statistics stored in local mobile cache.
class GameStats {
  const GameStats({
    this.plays = 0,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.highScore = 0,
    this.lastPlayedIso,
  });

  final int plays;
  final int wins;
  final int losses;
  final int draws;
  final int highScore;
  final String? lastPlayedIso;

  GameStats copyWith({
    int? plays,
    int? wins,
    int? losses,
    int? draws,
    int? highScore,
    String? lastPlayedIso,
  }) {
    return GameStats(
      plays: plays ?? this.plays,
      wins: wins ?? this.wins,
      losses: losses ?? this.losses,
      draws: draws ?? this.draws,
      highScore: highScore ?? this.highScore,
      lastPlayedIso: lastPlayedIso ?? this.lastPlayedIso,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'plays': plays,
        'wins': wins,
        'losses': losses,
        'draws': draws,
        'highScore': highScore,
        'lastPlayedIso': lastPlayedIso,
      };

  static GameStats fromJson(Map<String, dynamic> json) {
    return GameStats(
      plays: ((json['plays'] as num?) ?? 0).toInt(),
      wins: ((json['wins'] as num?) ?? 0).toInt(),
      losses: ((json['losses'] as num?) ?? 0).toInt(),
      draws: ((json['draws'] as num?) ?? 0).toInt(),
      highScore: ((json['highScore'] as num?) ?? 0).toInt(),
      lastPlayedIso: json['lastPlayedIso'] as String?,
    );
  }
}

/// Full resumable snapshot of a game stored in local device cache.
class CachedGameState {
  const CachedGameState({
    required this.gameId,
    required this.sessionId,
    required this.playerCount,
    required this.vsBot,
    required this.activePlayer,
    required this.moveCount,
    required this.scores,
    required this.isFinished,
    required this.winnerIndex,
    required this.durationSeconds,
    required this.updatedAtIso,
    required this.payload,
    this.difficulty = BotDifficulty.hard,
    this.playerNames = const <String>[],
  });

  final GameId gameId;
  final String sessionId;
  final int playerCount;
  final bool vsBot;
  final int activePlayer;
  final int moveCount;
  final List<int> scores;
  final bool isFinished;
  final int? winnerIndex;
  final int durationSeconds;
  final String updatedAtIso;
  final Map<String, dynamic> payload;
  final BotDifficulty difficulty;
  final List<String> playerNames;

  DateTime get updatedAt =>
      DateTime.tryParse(updatedAtIso) ?? DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'gameId': gameId.storageKey,
        'sessionId': sessionId,
        'playerCount': playerCount,
        'vsBot': vsBot,
        'activePlayer': activePlayer,
        'moveCount': moveCount,
        'scores': scores,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'durationSeconds': durationSeconds,
        'updatedAtIso': updatedAtIso,
        'payload': payload,
        'difficulty': difficulty.storageKey,
        'playerNames': playerNames,
      };

  static CachedGameState? fromJson(Map<String, dynamic> json) {
    final gameId = GameId.fromStorageKey(json['gameId'] as String?);
    if (gameId == null) return null;
    final rawScores = json['scores'];
    final scores = rawScores is List
        ? rawScores.map((e) => (e as num).toInt()).toList()
        : <int>[0, 0];
    final rawPayload = json['payload'];
    if (rawPayload is! Map<String, dynamic>) return null;

    final rawNames = json['playerNames'];
    final names = rawNames is List
        ? rawNames.map((e) => e.toString()).toList()
        : const <String>[];

    return CachedGameState(
      gameId: gameId,
      sessionId: (json['sessionId'] as String?) ?? '${gameId.storageKey}_0',
      playerCount: ((json['playerCount'] as num?) ?? 2).toInt(),
      vsBot: (json['vsBot'] as bool?) ?? false,
      activePlayer: ((json['activePlayer'] as num?) ?? 0).toInt(),
      moveCount: ((json['moveCount'] as num?) ?? 0).toInt(),
      scores: scores,
      isFinished: (json['isFinished'] as bool?) ?? false,
      winnerIndex: (json['winnerIndex'] as num?)?.toInt(),
      durationSeconds: ((json['durationSeconds'] as num?) ?? 0).toInt(),
      updatedAtIso:
          (json['updatedAtIso'] as String?) ?? DateTime.now().toIso8601String(),
      payload: rawPayload,
      difficulty: BotDifficulty.fromStorageKey(json['difficulty'] as String?),
      playerNames: names,
    );
  }
}

/// Entry in the user's chronological last-played game history log.
class PlayHistoryEntry {
  const PlayHistoryEntry({
    required this.sessionId,
    required this.gameId,
    required this.playerCount,
    required this.vsBot,
    required this.moveCount,
    required this.scores,
    required this.isFinished,
    required this.winnerIndex,
    required this.durationSeconds,
    required this.playedAtIso,
    this.difficulty = BotDifficulty.hard,
  });

  final String sessionId;
  final GameId gameId;
  final int playerCount;
  final bool vsBot;
  final int moveCount;
  final List<int> scores;
  final bool isFinished;
  final int? winnerIndex;
  final int durationSeconds;
  final String playedAtIso;
  final BotDifficulty difficulty;

  DateTime get playedAt =>
      DateTime.tryParse(playedAtIso) ?? DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'sessionId': sessionId,
        'gameId': gameId.storageKey,
        'playerCount': playerCount,
        'vsBot': vsBot,
        'moveCount': moveCount,
        'scores': scores,
        'isFinished': isFinished,
        'winnerIndex': winnerIndex,
        'durationSeconds': durationSeconds,
        'playedAtIso': playedAtIso,
        'difficulty': difficulty.storageKey,
      };

  static PlayHistoryEntry? fromJson(Map<String, dynamic> json) {
    final gameId = GameId.fromStorageKey(json['gameId'] as String?);
    if (gameId == null) return null;
    final rawScores = json['scores'];
    return PlayHistoryEntry(
      sessionId: (json['sessionId'] as String?) ?? '',
      gameId: gameId,
      playerCount: ((json['playerCount'] as num?) ?? 2).toInt(),
      vsBot: (json['vsBot'] as bool?) ?? false,
      moveCount: ((json['moveCount'] as num?) ?? 0).toInt(),
      scores: rawScores is List
          ? rawScores.map((e) => (e as num).toInt()).toList()
          : <int>[0, 0],
      isFinished: (json['isFinished'] as bool?) ?? false,
      winnerIndex: (json['winnerIndex'] as num?)?.toInt(),
      durationSeconds: ((json['durationSeconds'] as num?) ?? 0).toInt(),
      playedAtIso:
          (json['playedAtIso'] as String?) ?? DateTime.now().toIso8601String(),
      difficulty: BotDifficulty.fromStorageKey(json['difficulty'] as String?),
    );
  }
}

/// Persistent offline cache controller backed by SharedPreferences.
class AppCacheController extends ChangeNotifier {
  AppCacheController._(this._prefs);

  static const String _kLastGameKey = 'arcade_last_game_id_v1';
  static const String _kSnapshotsKey = 'arcade_snapshots_v1';
  static const String _kHistoryKey = 'arcade_play_history_v1';
  static const String _kAutoResumeKey = 'arcade_auto_resume_v1';
  static const String _kHapticsKey = 'arcade_haptics_v1';
  static const String _kSoundKey = 'arcade_sound_v1';
  static const String _kMusicKey = 'arcade_music_v1';
  static const String _kDefaultDifficultyKey = 'arcade_default_diff_v1';
  static const String _kGameDifficultiesKey = 'arcade_game_diffs_v1';
  static const String _kPlayerNamesKey = 'arcade_player_names_v1';
  static const String _kStatsKey = 'arcade_game_stats_v1';
  static const String _kPlayerHandleKey = 'cybus_player_handle_v2';
  static const String _kPlayerAvatarKey = 'cybus_player_avatar_v2';
  static const String _kFavoritesKey = 'cybus_favorites_v2';
  static const String _kPerformanceTierKey = 'cybus_performance_tier_v2';
  static const String _kDismissedUpdateKey = 'cybus_dismissed_update_v2';
  static const String _kLastUpdateCheckKey = 'cybus_last_update_check_v2';
  static const String _kManifestUrlKey = 'cybus_manifest_url_v2';
  static const String defaultManifestUrl =
      'https://cybus-arcade.github.io/releases/latest.json';
  static const int _maxHistoryEntries = 40;

  final SharedPreferences _prefs;

  GameId? _lastPlayedGameId;
  final Map<GameId, CachedGameState> _snapshots = <GameId, CachedGameState>{};
  final List<PlayHistoryEntry> _history = <PlayHistoryEntry>[];
  final Map<GameId, GameStats> _stats = <GameId, GameStats>{};
  final Map<GameId, BotDifficulty> _gameDifficulties = <GameId, BotDifficulty>{};
  final Set<String> _countedSessions = <String>{};
  final Set<GameId> _favorites = <GameId>{};

  bool _autoResumeLastGame = false;
  bool _hapticsEnabled = true;
  bool _soundEnabled = true;
  bool _musicEnabled = false;
  BotDifficulty _defaultDifficulty = BotDifficulty.hard;
  PerformanceTier _performanceTier = PerformanceTier.auto;
  String _playerHandle = 'Player 1';
  int _playerAvatarId = 0;
  String? _dismissedUpdateVersion;
  String? _lastUpdateCheckIso;
  String _manifestUrl = defaultManifestUrl;
  List<String> _playerNames = <String>[
    'Player 1',
    'Player 2',
    'Player 3',
    'Player 4',
    'Player 5',
    'Player 6',
    'Player 7',
    'Player 8',
  ];

  GameId? get lastPlayedGameId => _lastPlayedGameId;
  Map<GameId, CachedGameState> get snapshots =>
      Map<GameId, CachedGameState>.unmodifiable(_snapshots);
  List<PlayHistoryEntry> get history =>
      List<PlayHistoryEntry>.unmodifiable(_history);
  Map<GameId, GameStats> get allStats =>
      Map<GameId, GameStats>.unmodifiable(_stats);
  Set<GameId> get favorites => Set<GameId>.unmodifiable(_favorites);
  bool isFavorite(GameId id) => _favorites.contains(id);
  bool get autoResumeLastGame => _autoResumeLastGame;
  bool get hapticsEnabled => _hapticsEnabled;
  bool get soundEnabled => _soundEnabled;
  bool get musicEnabled => _musicEnabled;
  BotDifficulty get defaultDifficulty => _defaultDifficulty;
  PerformanceTier get performanceTier => _performanceTier;
  bool get animationsEnabled => _performanceTier != PerformanceTier.lite;
  bool get blurEnabled => _performanceTier == PerformanceTier.high;
  String get playerHandle => _playerHandle;
  int get playerAvatarId => _playerAvatarId;
  String? get dismissedUpdateVersion => _dismissedUpdateVersion;
  String? get lastUpdateCheckIso => _lastUpdateCheckIso;
  String get manifestUrl => _manifestUrl;
  List<String> get playerNames => List<String>.unmodifiable(_playerNames);

  int get totalPlays =>
      _stats.values.fold<int>(0, (sum, s) => sum + s.plays);

  int get totalWins =>
      _stats.values.fold<int>(0, (sum, s) => sum + s.wins);

  int get bestOverallScore {
    int best = 0;
    for (final s in _stats.values) {
      if (s.highScore > best) best = s.highScore;
    }
    return best;
  }

  int get distinctGamesPlayed =>
      _stats.values.where((s) => s.plays > 0).length +
      _snapshots.keys.where((id) => (_stats[id]?.plays ?? 0) == 0).length;

  String get playerTitle {
    final w = totalWins;
    final p = totalPlays;
    if (w >= 50 || p >= 100) return 'Cyber Legend';
    if (w >= 25 || p >= 50) return 'Arena Master';
    if (w >= 10 || p >= 25) return 'Tactician';
    if (w >= 3 || p >= 8) return 'Challenger';
    return 'Neon Rookie';
  }

  List<CybusAchievement> get achievements {
    final wins = totalWins;
    final plays = totalPlays;
    final explored = _stats.keys.length;
    final favCount = _favorites.length;
    final best = bestOverallScore;
    return <CybusAchievement>[
      CybusAchievement(
        id: 'first_victory',
        title: 'First Blood',
        subtitle: 'Win your first match in CYBUS',
        iconCode: 0xe838,
        progress: wins.clamp(0, 1),
        target: 1,
      ),
      CybusAchievement(
        id: 'explorer_5',
        title: 'Realm Hopper',
        subtitle: 'Complete matches in 5 different games',
        iconCode: 0xe87d,
        progress: explored.clamp(0, 5),
        target: 5,
      ),
      CybusAchievement(
        id: 'favorites_3',
        title: 'Curator',
        subtitle: 'Save 3 favorite games to your deck',
        iconCode: 0xe87e,
        progress: favCount.clamp(0, 3),
        target: 3,
      ),
      CybusAchievement(
        id: 'veteran_20',
        title: 'Arena Regular',
        subtitle: 'Finish 20 offline matches',
        iconCode: 0xea65,
        progress: plays.clamp(0, 20),
        target: 20,
      ),
      CybusAchievement(
        id: 'champion_10',
        title: 'Apex Striker',
        subtitle: 'Claim 10 victories across any games',
        iconCode: 0xf0533,
        progress: wins.clamp(0, 10),
        target: 10,
      ),
      CybusAchievement(
        id: 'high_scorer',
        title: 'Score Breaker',
        subtitle: 'Reach a personal best of 50+ points',
        iconCode: 0xe546,
        progress: best.clamp(0, 50),
        target: 50,
      ),
    ];
  }

  List<GameId> recommendedGames(List<GameMeta> catalog) {
    final playedCats = <GameCategory, int>{};
    for (final entry in _history.take(12)) {
      final cat = GameCatalog.byId(entry.gameId).category;
      playedCats[cat] = (playedCats[cat] ?? 0) + 1;
    }
    final favCats = <GameCategory>{
      for (final id in _favorites) GameCatalog.byId(id).category,
    };

    final scored = <(GameId, int)>[];
    for (final meta in catalog) {
      int score = 0;
      if (_favorites.contains(meta.id)) score -= 5; // surface fresh picks first
      if ((_stats[meta.id]?.plays ?? 0) == 0) score += 4;
      if (favCats.contains(meta.category)) score += 6;
      score += (playedCats[meta.category] ?? 0) * 2;
      if (meta.isPopular) score += 2;
      scored.add((meta.id, score));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.take(10).map((e) => e.$1).toList();
  }

  List<GameId> get recentlyAddedGames => const <GameId>[
        GameId.ultimateTicTacToe,
        GameId.chainReaction,
        GameId.tafl,
        GameId.waterSort,
        GameId.spaceInvaders,
        GameId.asteroidBlaster,
        GameId.triviaBlitz,
        GameId.knifeHit,
        GameId.carrom,
        GameId.blackjack,
      ];

  CachedGameState? get lastPlayedSnapshot =>
      _lastPlayedGameId != null ? _snapshots[_lastPlayedGameId] : null;

  CachedGameState? snapshotFor(GameId id) => _snapshots[id];

  GameStats statsFor(GameId id) => _stats[id] ?? const GameStats();

  BotDifficulty difficultyFor(GameId id) =>
      _gameDifficulties[id] ?? _defaultDifficulty;

  static Future<AppCacheController> load([SharedPreferences? prefs]) async {
    final instance = prefs ?? await SharedPreferences.getInstance();
    final controller = AppCacheController._(instance);
    controller._hydrate();
    ArcadeAudioService.instance.configure(
      soundEnabled: controller._soundEnabled,
      musicEnabled: controller._musicEnabled,
    );
    return controller;
  }

  void _hydrate() {
    _lastPlayedGameId = GameId.fromStorageKey(_prefs.getString(_kLastGameKey));
    _autoResumeLastGame = _prefs.getBool(_kAutoResumeKey) ?? false;
    _hapticsEnabled = _prefs.getBool(_kHapticsKey) ?? true;
    _soundEnabled = _prefs.getBool(_kSoundKey) ?? true;
    _musicEnabled = _prefs.getBool(_kMusicKey) ?? false;
    _defaultDifficulty =
        BotDifficulty.fromStorageKey(_prefs.getString(_kDefaultDifficultyKey));
    _performanceTier =
        PerformanceTier.fromStorageKey(_prefs.getString(_kPerformanceTierKey));
    _playerAvatarId = (_prefs.getInt(_kPlayerAvatarKey) ?? 0).clamp(0, 11);
    _dismissedUpdateVersion = _prefs.getString(_kDismissedUpdateKey);
    _lastUpdateCheckIso = _prefs.getString(_kLastUpdateCheckKey);
    final savedUrl = _prefs.getString(_kManifestUrlKey);
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      _manifestUrl = savedUrl.trim();
    }

    final savedFavs = _prefs.getStringList(_kFavoritesKey);
    if (savedFavs != null) {
      for (final raw in savedFavs) {
        final id = GameId.fromStorageKey(raw);
        if (id != null) _favorites.add(id);
      }
    }

    final savedNames = _prefs.getStringList(_kPlayerNamesKey);
    if (savedNames != null && savedNames.isNotEmpty) {
      for (int i = 0; i < savedNames.length && i < _playerNames.length; i++) {
        if (savedNames[i].trim().isNotEmpty) {
          _playerNames[i] = savedNames[i].trim();
        }
      }
    }
    final savedHandle = _prefs.getString(_kPlayerHandleKey);
    _playerHandle = (savedHandle != null && savedHandle.trim().isNotEmpty)
        ? savedHandle.trim()
        : _playerNames[0];

    _decodeMap(_prefs.getString(_kSnapshotsKey), (key, val) {
      final snap = CachedGameState.fromJson(val);
      if (snap != null) _snapshots[snap.gameId] = snap;
    });

    _decodeMap(_prefs.getString(_kStatsKey), (key, val) {
      final id = GameId.fromStorageKey(key);
      if (id != null) _stats[id] = GameStats.fromJson(val);
    });

    final rawDiffs = _prefs.getString(_kGameDifficultiesKey);
    if (rawDiffs != null && rawDiffs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDiffs);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            final id = GameId.fromStorageKey(entry.key);
            if (id != null && entry.value is String) {
              _gameDifficulties[id] =
                  BotDifficulty.fromStorageKey(entry.value as String);
            }
          }
        }
      } catch (_) {}
    }

    final rawHistory = _prefs.getString(_kHistoryKey);
    if (rawHistory != null && rawHistory.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHistory);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final entry = PlayHistoryEntry.fromJson(item);
              if (entry != null) {
                _history.add(entry);
                if (entry.isFinished) _countedSessions.add(entry.sessionId);
              }
            }
          }
        }
      } catch (_) {}
    }
  }

  void _decodeMap(
    String? raw,
    void Function(String key, Map<String, dynamic> value) onItem,
  ) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            onItem(entry.key, entry.value as Map<String, dynamic>);
          }
        }
      }
    } catch (_) {}
  }

  /// Saves current game state and updates last-played, history, and stats.
  Future<void> saveGameState(CachedGameState state) async {
    _lastPlayedGameId = state.gameId;
    _snapshots[state.gameId] = state;

    if (state.moveCount > 0 || state.isFinished) {
      _history.removeWhere((e) => e.sessionId == state.sessionId);
      _history.insert(
        0,
        PlayHistoryEntry(
          sessionId: state.sessionId,
          gameId: state.gameId,
          playerCount: state.playerCount,
          vsBot: state.vsBot,
          moveCount: state.moveCount,
          scores: List<int>.from(state.scores),
          isFinished: state.isFinished,
          winnerIndex: state.winnerIndex,
          durationSeconds: state.durationSeconds,
          playedAtIso: state.updatedAtIso,
          difficulty: state.difficulty,
        ),
      );
      if (_history.length > _maxHistoryEntries) {
        _history.removeRange(_maxHistoryEntries, _history.length);
      }
    }

    if (state.isFinished && !_countedSessions.contains(state.sessionId)) {
      _countedSessions.add(state.sessionId);
      final current = statsFor(state.gameId);
      final p0Score = state.scores.isNotEmpty ? state.scores[0] : 0;
      final bestScore = p0Score > current.highScore ? p0Score : current.highScore;

      int wins = current.wins;
      int losses = current.losses;
      int draws = current.draws;
      if (state.winnerIndex == null) {
        draws++;
      } else if (state.winnerIndex == 0) {
        wins++;
      } else if (state.vsBot) {
        losses++;
      }

      _stats[state.gameId] = current.copyWith(
        plays: current.plays + 1,
        wins: wins,
        losses: losses,
        draws: draws,
        highScore: bestScore,
        lastPlayedIso: state.updatedAtIso,
      );
    }

    notifyListeners();
    await _persistAll();
  }

  /// Records a completed match result directly (returns true if new high score achieved).
  Future<bool> recordResult({
    required GameId gameId,
    required String sessionId,
    required int playerCount,
    required bool vsBot,
    required BotDifficulty difficulty,
    required int moveCount,
    required List<int> scores,
    required int? winnerIndex,
    required int durationSeconds,
  }) async {
    final prevHigh = statsFor(gameId).highScore;
    final p0Score = scores.isNotEmpty ? scores[0] : 0;
    final isNewHigh = p0Score > prevHigh && p0Score > 0;

    await saveGameState(
      CachedGameState(
        gameId: gameId,
        sessionId: sessionId,
        playerCount: playerCount,
        vsBot: vsBot,
        activePlayer: 0,
        moveCount: moveCount,
        scores: scores,
        isFinished: true,
        winnerIndex: winnerIndex,
        durationSeconds: durationSeconds,
        updatedAtIso: DateTime.now().toIso8601String(),
        payload: const <String, dynamic>{},
        difficulty: difficulty,
      ),
    );
    return isNewHigh;
  }

  Future<void> markGameOpened(GameId gameId) async {
    final changed = _lastPlayedGameId != gameId;
    _lastPlayedGameId = gameId;
    if (changed) {
      Future<void>.microtask(() {
        if (hasListeners) notifyListeners();
      });
    }
    await _prefs.setString(_kLastGameKey, gameId.storageKey);
  }

  Future<void> clearSnapshot(GameId gameId) async {
    _snapshots.remove(gameId);
    notifyListeners();
    await _persistSnapshots();
  }

  Future<void> setDifficultyFor(GameId gameId, BotDifficulty difficulty) async {
    _gameDifficulties[gameId] = difficulty;
    _defaultDifficulty = difficulty;
    notifyListeners();
    final map = <String, String>{
      for (final e in _gameDifficulties.entries)
        e.key.storageKey: e.value.storageKey,
    };
    await Future.wait(<Future<bool>>[
      _prefs.setString(_kDefaultDifficultyKey, difficulty.storageKey),
      _prefs.setString(_kGameDifficultiesKey, jsonEncode(map)),
    ]);
  }

  Future<void> setPlayerNames(List<String> names) async {
    for (int i = 0; i < names.length && i < _playerNames.length; i++) {
      final trimmed = names[i].trim();
      _playerNames[i] = trimmed.isEmpty ? 'Player ${i + 1}' : trimmed;
    }
    notifyListeners();
    await _prefs.setStringList(_kPlayerNamesKey, _playerNames);
  }

  Future<void> setAutoResumeLastGame(bool value) async {
    _autoResumeLastGame = value;
    notifyListeners();
    await _prefs.setBool(_kAutoResumeKey, value);
  }

  Future<void> setHapticsEnabled(bool value) async {
    _hapticsEnabled = value;
    notifyListeners();
    await _prefs.setBool(_kHapticsKey, value);
  }

  Future<void> setSoundEnabled(bool value) async {
    _soundEnabled = value;
    ArcadeAudioService.instance.configure(
      soundEnabled: _soundEnabled,
      musicEnabled: _musicEnabled,
    );
    notifyListeners();
    await _prefs.setBool(_kSoundKey, value);
  }

  Future<void> setMusicEnabled(bool value) async {
    _musicEnabled = value;
    ArcadeAudioService.instance.configure(
      soundEnabled: _soundEnabled,
      musicEnabled: _musicEnabled,
    );
    notifyListeners();
    await _prefs.setBool(_kMusicKey, value);
  }

  Future<void> setPlayerProfile({
    required String handle,
    required int avatarId,
  }) async {
    final clean = handle.trim().isEmpty ? 'Player 1' : handle.trim();
    _playerHandle = clean;
    _playerAvatarId = avatarId.clamp(0, 11);
    _playerNames[0] = clean;
    notifyListeners();
    await Future.wait(<Future<bool>>[
      _prefs.setString(_kPlayerHandleKey, _playerHandle),
      _prefs.setInt(_kPlayerAvatarKey, _playerAvatarId),
      _prefs.setStringList(_kPlayerNamesKey, _playerNames),
    ]);
  }

  Future<void> toggleFavorite(GameId id) async {
    if (_favorites.contains(id)) {
      _favorites.remove(id);
    } else {
      _favorites.add(id);
    }
    notifyListeners();
    await _prefs.setStringList(
      _kFavoritesKey,
      _favorites.map((e) => e.storageKey).toList(),
    );
  }

  Future<void> setPerformanceTier(PerformanceTier tier) async {
    _performanceTier = tier;
    notifyListeners();
    await _prefs.setString(_kPerformanceTierKey, tier.storageKey);
  }

  Future<void> setDismissedUpdateVersion(String? version) async {
    _dismissedUpdateVersion = version;
    notifyListeners();
    if (version == null || version.isEmpty) {
      await _prefs.remove(_kDismissedUpdateKey);
    } else {
      await _prefs.setString(_kDismissedUpdateKey, version);
    }
  }

  Future<void> setLastUpdateCheckIso(String iso) async {
    _lastUpdateCheckIso = iso;
    notifyListeners();
    await _prefs.setString(_kLastUpdateCheckKey, iso);
  }

  Future<void> setManifestUrl(String url) async {
    final clean = url.trim().isEmpty ? defaultManifestUrl : url.trim();
    _manifestUrl = clean;
    notifyListeners();
    await _prefs.setString(_kManifestUrlKey, _manifestUrl);
  }

  Future<void> clearAllHistoryAndSnapshots() async {
    _lastPlayedGameId = null;
    _snapshots.clear();
    _history.clear();
    _stats.clear();
    _countedSessions.clear();
    notifyListeners();
    await Future.wait(<Future<bool>>[
      _prefs.remove(_kLastGameKey),
      _prefs.remove(_kSnapshotsKey),
      _prefs.remove(_kHistoryKey),
      _prefs.remove(_kStatsKey),
    ]);
  }

  Future<void> _persistAll() async {
    final statsJson = <String, dynamic>{
      for (final e in _stats.entries) e.key.storageKey: e.value.toJson(),
    };
    await Future.wait(<Future<bool>>[
      if (_lastPlayedGameId != null)
        _prefs.setString(_kLastGameKey, _lastPlayedGameId!.storageKey),
      _prefs.setString(_kSnapshotsKey, _encodeSnapshots()),
      _prefs.setString(
        _kHistoryKey,
        jsonEncode(_history.map((e) => e.toJson()).toList()),
      ),
      _prefs.setString(_kStatsKey, jsonEncode(statsJson)),
    ]);
  }

  Future<void> _persistSnapshots() async {
    await _prefs.setString(_kSnapshotsKey, _encodeSnapshots());
  }

  String _encodeSnapshots() {
    final map = <String, dynamic>{
      for (final entry in _snapshots.entries)
        entry.key.storageKey: entry.value.toJson(),
    };
    return jsonEncode(map);
  }
}

/// Formats relative offline timestamps without external intl dependencies.
String formatRelativeTime(DateTime dateTime) {
  final diff = DateTime.now().difference(dateTime);
  if (diff.inSeconds < 45) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  final month = dateTime.month.toString().padLeft(2, '0');
  final day = dateTime.day.toString().padLeft(2, '0');
  return '${dateTime.year}-$month-$day';
}

String formatDurationCompact(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  if (m == 0) return '${s}s';
  return '${m}m ${s.toString().padLeft(2, '0')}s';
}
