import 'package:flutter/material.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/game_artwork.dart';

/// Bottom sheet displaying chronological locally cached play history.
class HistorySheet extends StatelessWidget {
  const HistorySheet({
    super.key,
    required this.cache,
    required this.onSelectGame,
  });

  final AppCacheController cache;
  final void Function(GameId gameId, {bool forceFresh}) onSelectGame;

  @override
  Widget build(BuildContext context) {
    final entries = cache.history;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.history_rounded,
                    color: ArcadeColors.cyan,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Last Played History',
                      style: TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (entries.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        ArcadeHaptics.medium(enabled: cache.hapticsEnabled);
                        cache.clearAllHistoryAndSnapshots();
                        Navigator.of(context).pop();
                      },
                      child: const Text(
                        'Clear',
                        style: TextStyle(
                          color: ArcadeColors.coral,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Stored locally in your device cache — available anytime offline.',
                style: TextStyle(
                  color: ArcadeColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 14),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Column(
                    children: <Widget>[
                      Icon(
                        Icons.sports_esports_outlined,
                        size: 44,
                        color: ArcadeColors.textMuted.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'No cached matches yet',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Start any game and your progress is auto-saved here.',
                        style: TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final meta = GameCatalog.byId(entry.gameId);
                      final activeSnap = cache.snapshotFor(entry.gameId);
                      final canResume = !entry.isFinished &&
                          activeSnap != null &&
                          activeSnap.sessionId == entry.sessionId;

                      final String resultText;
                      final Color badgeColor;
                      if (!entry.isFinished) {
                        resultText = 'In Progress · Move ${entry.moveCount}';
                        badgeColor = ArcadeColors.amber;
                      } else if (entry.winnerIndex == null) {
                        resultText = 'Draw · ${entry.moveCount} moves';
                        badgeColor = ArcadeColors.textSecondary;
                      } else {
                        resultText =
                            '${ArcadeColors.playerName(entry.winnerIndex!, isBot: entry.vsBot)} Won';
                        badgeColor = ArcadeColors.playerColor(entry.winnerIndex!);
                      }

                      final modeLabel = entry.vsBot
                          ? 'vs AI'
                          : '${entry.playerCount}P Pass';

                      return Material(
                        color: ArcadeColors.bgElevated.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          onTap: () {
                            Navigator.of(context).pop();
                            onSelectGame(entry.gameId, forceFresh: !canResume);
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: canResume
                                    ? meta.accentColor.withValues(alpha: 0.45)
                                    : ArcadeColors.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                GameArtwork(gameId: entry.gameId, size: 44),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Flexible(
                                            child: Text(
                                              meta.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: ArcadeColors.textPrimary,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14.5,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            formatRelativeTime(entry.playedAt),
                                            style: const TextStyle(
                                              color: ArcadeColors.textMuted,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: <Widget>[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: badgeColor.withValues(
                                                  alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              resultText,
                                              style: TextStyle(
                                                color: badgeColor,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '$modeLabel · ${formatDurationCompact(entry.durationSeconds)}',
                                            style: const TextStyle(
                                              color: ArcadeColors.textSecondary,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  canResume
                                      ? Icons.play_circle_filled_rounded
                                      : Icons.replay_rounded,
                                  color: meta.accentColor,
                                  size: 24,
                                ),
                              ],
                            ),
                          ),
                        ),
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
}
