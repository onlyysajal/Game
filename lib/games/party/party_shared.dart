import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/audio/arcade_audio_service.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';

/// Resolved initial configuration for a Party screen from launchConfig / snapshot.
class PartyMatchConfig {
  const PartyMatchConfig({
    required this.vsBot,
    required this.playerCount,
    required this.difficulty,
    required this.playerNames,
  });

  final bool vsBot;
  final int playerCount;
  final BotDifficulty difficulty;
  final List<String> playerNames;

  factory PartyMatchConfig.resolve({
    required GameId gameId,
    required AppCacheController cache,
    CachedGameState? snapshot,
    GameLaunchConfig? launchConfig,
  }) {
    final meta = GameCatalog.byId(gameId);
    final bool vsBot = launchConfig?.vsBot ?? snapshot?.vsBot ?? false;
    final int rawCount = vsBot
        ? 2
        : (launchConfig?.playerCount ??
            snapshot?.playerCount ??
            meta.minPlayers);
    final int playerCount = rawCount.clamp(meta.minPlayers, meta.maxPlayers);
    final BotDifficulty difficulty = launchConfig?.difficulty ??
        snapshot?.difficulty ??
        cache.difficultyFor(gameId);
    final List<String> names =
        (launchConfig?.playerNames.isNotEmpty ?? false)
            ? launchConfig!.playerNames
            : (snapshot?.playerNames.isNotEmpty ?? false)
                ? snapshot!.playerNames
                : cache.playerNames;

    return PartyMatchConfig(
      vsBot: vsBot,
      playerCount: playerCount,
      difficulty: difficulty,
      playerNames: names,
    );
  }
}

/// Shared helpers for naming, winner computation, and persistent result saving.
abstract final class PartyHelpers {
  static String playerName(
    int index, {
    required bool vsBot,
    required BotDifficulty difficulty,
    required List<String> playerNames,
    int playerCount = 2,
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

  /// Returns the unique highest-scoring non-eliminated player index, or null on tie.
  static int? computeTopScorer(
    List<int> scores, {
    Set<int> eliminated = const <int>{},
  }) {
    int? bestIdx;
    int bestScore = -9999999;
    bool tied = false;
    for (int i = 0; i < scores.length; i++) {
      if (eliminated.contains(i)) continue;
      final s = scores[i];
      if (s > bestScore) {
        bestScore = s;
        bestIdx = i;
        tied = false;
      } else if (s == bestScore) {
        tied = true;
      }
    }
    return tied ? null : bestIdx;
  }

  /// Builds a concise end-of-match summary string.
  static String buildScoreSummary(
    List<int> scores, {
    required bool vsBot,
    required BotDifficulty difficulty,
    required List<String> playerNames,
    int? winnerIndex,
    String unit = 'pts',
  }) {
    if (winnerIndex == null) {
      final top = scores.isEmpty
          ? 0
          : scores.reduce((a, b) => a > b ? a : b);
      return 'Deadlock tie at $top $unit!';
    }
    final winner = playerName(
      winnerIndex,
      vsBot: vsBot,
      difficulty: difficulty,
      playerNames: playerNames,
      playerCount: scores.length,
    );
    return '$winner takes the crown with ${scores[winnerIndex]} $unit!';
  }

  /// Plays win/lose SFX and records match result into AppCacheController.
  static Future<bool> finishAndRecord({
    required AppCacheController cache,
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
    ArcadeHaptics.heavy(enabled: cache.hapticsEnabled);
    if (winnerIndex != null) {
      await ArcadeAudioService.instance.playSfx(
        vsBot && winnerIndex != 0 ? ArcadeSfx.lose : ArcadeSfx.win,
      );
    } else {
      await ArcadeAudioService.instance.playSfx(ArcadeSfx.score);
    }
    return cache.recordResult(
      gameId: gameId,
      sessionId: sessionId,
      playerCount: playerCount,
      vsBot: vsBot,
      difficulty: difficulty,
      moveCount: moveCount,
      scores: scores,
      winnerIndex: winnerIndex,
      durationSeconds: durationSeconds,
    );
  }
}

/// Compact scrollable scoreboard shown inside the board area when >4 players
/// are playing (since PlayerTurnHud displays up to 4 cards).
class PartyExtendedScoreStrip extends StatelessWidget {
  const PartyExtendedScoreStrip({
    super.key,
    required this.playerCount,
    required this.activePlayer,
    required this.scores,
    required this.playerNames,
    required this.vsBot,
    required this.difficulty,
    this.eliminated = const <int>{},
    this.unit = '',
  });

  final int playerCount;
  final int activePlayer;
  final List<int> scores;
  final List<String> playerNames;
  final bool vsBot;
  final BotDifficulty difficulty;
  final Set<int> eliminated;
  final String unit;

  @override
  Widget build(BuildContext context) {
    if (playerCount <= 4) return const SizedBox.shrink();
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: playerCount,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final color =
              ArcadeColors.playerColor(i % ArcadeColors.playerColors.length);
          final isActive = i == activePlayer;
          final isOut = eliminated.contains(i);
          final name = PartyHelpers.playerName(
            i,
            vsBot: vsBot,
            difficulty: difficulty,
            playerNames: playerNames,
            playerCount: playerCount,
          );
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? color.withValues(alpha: 0.22)
                  : ArcadeColors.bgElevated.withValues(alpha: isOut ? 0.35 : 0.9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isActive ? color : ArcadeColors.borderSubtle,
                width: isActive ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  name,
                  style: TextStyle(
                    color: isOut
                        ? ArcadeColors.textMuted
                        : isActive
                            ? color
                            : ArcadeColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    decoration: isOut ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  unit.isEmpty ? '${scores[i]}' : '${scores[i]}$unit',
                  style: TextStyle(
                    color: isOut ? ArcadeColors.textMuted : color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Neon countdown bar + seconds badge used by timed party rounds.
class PartyTimerBar extends StatelessWidget {
  const PartyTimerBar({
    super.key,
    required this.secondsLeft,
    required this.totalSeconds,
    this.accentColor = ArcadeColors.cyan,
    this.label,
  });

  final double secondsLeft;
  final double totalSeconds;
  final Color accentColor;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ratio = totalSeconds <= 0
        ? 0.0
        : (secondsLeft / totalSeconds).clamp(0.0, 1.0);
    final urgent = secondsLeft <= 5.0;
    final barColor = urgent ? ArcadeColors.coral : accentColor;
    final displaySecs = secondsLeft.ceil().clamp(0, 999);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              Icons.timer_rounded,
              size: 16,
              color: barColor,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label ?? 'TIME LEFT',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: barColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: barColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: barColor.withValues(alpha: 0.6)),
              ),
              child: Text(
                '${displaySecs}s',
                style: TextStyle(
                  color: barColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 7,
            backgroundColor: ArcadeColors.bgElevated,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}

/// Framed neon surface container for party cards and arenas.
class PartyCardFrame extends StatelessWidget {
  const PartyCardFrame({
    super.key,
    required this.accentColor,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Color accentColor;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.48),
          width: 1.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accentColor.withValues(alpha: 0.16),
            blurRadius: 24,
            spreadRadius: 1,
          ),
        ],
      ),
      child: child,
    );
  }
}
