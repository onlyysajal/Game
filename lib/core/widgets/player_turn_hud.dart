import 'package:flutter/material.dart';
import '../models/game_meta.dart';
import '../theme/arcade_theme.dart';

/// Displays active players, live scores, custom names, turn handoff glow, and eliminations.
class PlayerTurnHud extends StatelessWidget {
  const PlayerTurnHud({
    super.key,
    required this.playerCount,
    required this.activePlayer,
    required this.scores,
    this.vsBot = false,
    this.difficulty,
    this.playerNames = const <String>[],
    this.eliminatedPlayers = const <int>{},
    this.scoreUnit = '',
    this.statusBanner,
    this.vertical = false,
  });

  final int playerCount;
  final int activePlayer;
  final List<int> scores;
  final bool vsBot;
  final BotDifficulty? difficulty;
  final List<String> playerNames;
  final Set<int> eliminatedPlayers;
  final String scoreUnit;
  final String? statusBanner;
  final bool vertical;

  String _nameFor(int i) {
    if (vsBot && i > 0) {
      if (playerCount <= 2) {
        return difficulty != null ? 'Bot · ${difficulty!.label}' : 'Arcade Bot';
      }
      return 'Bot $i';
    }
    if (i < playerNames.length && playerNames[i].trim().isNotEmpty) {
      return playerNames[i].trim();
    }
    return ArcadeColors.playerName(i, isBot: vsBot);
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = playerCount.clamp(1, 4);
    final cards = List<Widget>.generate(visibleCount, (i) {
      final isActive = i == activePlayer;
      final isEliminated = eliminatedPlayers.contains(i);
      final color = ArcadeColors.playerColor(i % ArcadeColors.playerColors.length);
      final score = i < scores.length ? scores[i] : 0;
      final name = _nameFor(i);

      final pill = AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: vertical ? 14 : (visibleCount >= 3 ? 6 : 10),
          vertical: vertical ? 10 : 8,
        ),
        decoration: BoxDecoration(
          color: isActive
              ? color.withValues(alpha: 0.16)
              : ArcadeColors.bgSurface.withValues(alpha: isEliminated ? 0.4 : 0.85),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isActive
                ? color
                : ArcadeColors.borderSubtle
                    .withValues(alpha: isEliminated ? 0.1 : 0.22),
            width: isActive ? 1.8 : 1.0,
          ),
          boxShadow: isActive
              ? <BoxShadow>[
                  BoxShadow(
                    color: color.withValues(alpha: 0.28),
                    blurRadius: 14,
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: (!vertical && visibleCount >= 3)
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isEliminated ? ArcadeColors.textMuted : color,
                          boxShadow: isActive
                              ? <BoxShadow>[BoxShadow(color: color, blurRadius: 8)]
                              : const <BoxShadow>[],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isEliminated
                                ? ArcadeColors.textMuted
                                : isActive
                                    ? ArcadeColors.textPrimary
                                    : ArcadeColors.textSecondary,
                            fontWeight:
                                isActive ? FontWeight.w800 : FontWeight.w600,
                            fontSize: 11,
                            decoration:
                                isEliminated ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color:
                            color.withValues(alpha: isEliminated ? 0.08 : 0.18),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        scoreUnit.isEmpty ? '$score' : '$score$scoreUnit',
                        maxLines: 1,
                        style: TextStyle(
                          color: isEliminated ? ArcadeColors.textMuted : color,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                mainAxisSize: vertical ? MainAxisSize.max : MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isEliminated ? ArcadeColors.textMuted : color,
                      boxShadow: isActive
                          ? <BoxShadow>[BoxShadow(color: color, blurRadius: 8)]
                          : const <BoxShadow>[],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isEliminated
                            ? ArcadeColors.textMuted
                            : isActive
                                ? ArcadeColors.textPrimary
                                : ArcadeColors.textSecondary,
                        fontWeight:
                            isActive ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 12.5,
                        decoration:
                            isEliminated ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color:
                            color.withValues(alpha: isEliminated ? 0.08 : 0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        scoreUnit.isEmpty ? '$score' : '$score$scoreUnit',
                        maxLines: 1,
                        style: TextStyle(
                          color: isEliminated ? ArcadeColors.textMuted : color,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      );

      if (vertical) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: pill,
        );
      }
      return Expanded(
        child: Padding(
          padding: EdgeInsets.only(right: i < visibleCount - 1 ? 8 : 0),
          child: pill,
        ),
      );
    });

    final turnBanner = AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: statusBanner == null
          ? const SizedBox.shrink()
          : Container(
              key: ValueKey<String>(statusBanner!),
              margin: EdgeInsets.only(top: vertical ? 4 : 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: ArcadeColors.playerColor(
                        activePlayer % ArcadeColors.playerColors.length)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: ArcadeColors.playerColor(
                          activePlayer % ArcadeColors.playerColors.length)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                statusBanner!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ArcadeColors.playerColor(
                      activePlayer % ArcadeColors.playerColors.length),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
    );

    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ...cards,
          turnBanner,
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(children: cards),
        turnBanner,
      ],
    );
  }
}
