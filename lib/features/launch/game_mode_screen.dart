import 'package:flutter/material.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/theme/game_themes.dart';
import '../../core/utils/responsive.dart';
import '../../core/widgets/ambient_backdrop.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/cybus_branding.dart';
import '../../core/widgets/game_artwork.dart';

/// Per-game themed Info, Instructions & Mode Selection screen for CYBUS.
class GameModeScreen extends StatefulWidget {
  const GameModeScreen({
    super.key,
    required this.meta,
    required this.cache,
    required this.onStartGame,
  });

  final GameMeta meta;
  final AppCacheController cache;
  final void Function(GameLaunchConfig config, {bool resumeSaved}) onStartGame;

  @override
  State<GameModeScreen> createState() => _GameModeScreenState();
}

class _GameModeScreenState extends State<GameModeScreen> {
  late int _playerCount;
  late BotDifficulty _difficulty;
  late List<String> _names;
  bool _showAllRules = false;

  @override
  void initState() {
    super.initState();
    _playerCount = widget.meta.minPlayers.clamp(2, widget.meta.maxPlayers);
    _difficulty = widget.cache.difficultyFor(widget.meta.id);
    _names = List<String>.from(widget.cache.playerNames);
  }

  Future<void> _editPlayerName(int index) async {
    final controller = TextEditingController(text: _names[index]);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Player ${index + 1} Name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 16,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'Enter player name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null && mounted) {
      setState(() {
        _names[index] = result.isEmpty ? 'Player ${index + 1}' : result;
      });
      await widget.cache.setPlayerNames(_names);
    }
  }

  List<int> _supportedCounts() {
    final maxAllowed = widget.meta.maxPlayers.clamp(2, 6);
    final minAllowed = widget.meta.minPlayers.clamp(2, maxAllowed);
    return <int>[
      for (int c = minAllowed; c <= maxAllowed; c++) c,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    final theme = GameThemes.of(meta.id);
    final metrics = ResponsiveMetrics.of(context);

    return AnimatedBuilder(
      animation: widget.cache,
      builder: (context, _) {
        final stats = widget.cache.statsFor(meta.id);
        final savedSnap = widget.cache.snapshotFor(meta.id);
        final hasResume = savedSnap != null &&
            !savedSnap.isFinished &&
            savedSnap.moveCount > 0;
        final isFav = widget.cache.isFavorite(meta.id);
        final allowBlur = widget.cache.blurEnabled;

        return Scaffold(
          body: AmbientBackdrop(
            primaryGlow: theme.primary,
            secondaryGlow: theme.secondary,
            bgTop: theme.bgTop,
            bgBottom: theme.bgBottom,
            patternStyle: theme.pattern,
            patternAngle: theme.patternAngle,
            animate: widget.cache.animationsEnabled,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.horizontalPadding,
                  vertical: 14,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                      Row(
                        children: <Widget>[
                          ArcadeIconPill(
                            icon: Icons.arrow_back_rounded,
                            tooltip: 'Back to CYBUS',
                            onTap: () {
                              ArcadeHaptics.tap(
                                  enabled: widget.cache.hapticsEnabled);
                              Navigator.of(context).pop();
                            },
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'CYBUS · ${meta.category.label.toUpperCase()}',
                                  style: TextStyle(
                                    color: theme.primary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.3,
                                  ),
                                ),
                                Text(
                                  meta.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: ArcadeColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ArcadeIconPill(
                            icon: isFav
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            tooltip: isFav
                                ? 'Remove from Favorites'
                                : 'Add to Favorites',
                            color: isFav
                                ? ArcadeColors.magenta
                                : ArcadeColors.textSecondary,
                            onTap: () {
                              ArcadeHaptics.tap(
                                  enabled: widget.cache.hapticsEnabled);
                              widget.cache.toggleFavorite(meta.id);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Hero per-game banner artwork
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0.95, end: 1.0),
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (context, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: GameCoverBanner(
                          gameId: meta.id,
                          height: 112,
                          badge: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              meta.minPlayers == meta.maxPlayers
                                  ? '${meta.minPlayers}P'
                                  : '${meta.minPlayers}-${meta.maxPlayers}P',
                              style: TextStyle(
                                color: theme.secondary,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Stats Strip
                      CybusGlassCard(
                        accentColor: theme.primary,
                        secondaryColor: theme.secondary,
                        enableBlur: allowBlur,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: _StatCell(
                                label: 'PLAYS',
                                value: '${stats.plays}',
                                color: theme.primary,
                              ),
                            ),
                            Expanded(
                              child: _StatCell(
                                label: 'WINS',
                                value: '${stats.wins}',
                                color: ArcadeColors.emerald,
                              ),
                            ),
                            Expanded(
                              child: _StatCell(
                                label: 'BEST',
                                value: '${stats.highScore}',
                                color: ArcadeColors.amber,
                              ),
                            ),
                            Expanded(
                              child: _StatCell(
                                label: 'AI MODE',
                                value: meta.supportsBot ? 'Easy-Super' : 'Local',
                                color: theme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Resume Saved Match Banner
                      if (hasResume) ...<Widget>[
                        CybusGlassCard(
                          accentColor: ArcadeColors.amber,
                          enableBlur: allowBlur,
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: ArcadeColors.amber
                                      .withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.history_toggle_off_rounded,
                                  color: ArcadeColors.amber,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const Text(
                                      'Saved Match In Progress',
                                      style: TextStyle(
                                        color: ArcadeColors.textPrimary,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Move ${savedSnap.moveCount} · ${savedSnap.vsBot ? "vs Bot" : "${savedSnap.playerCount}P Pass & Play"}',
                                      style: const TextStyle(
                                        color: ArcadeColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ArcadeButton(
                                label: 'RESUME',
                                icon: Icons.play_arrow_rounded,
                                color: ArcadeColors.amber,
                                compact: true,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () {
                                  widget.onStartGame(
                                    GameLaunchConfig(
                                      isPassAndPlay: !savedSnap.vsBot,
                                      playerCount: savedSnap.playerCount,
                                      playerNames:
                                          savedSnap.playerNames.isNotEmpty
                                              ? savedSnap.playerNames
                                              : _names,
                                      difficulty: savedSnap.difficulty,
                                    ),
                                    resumeSaved: true,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      // Game Instructions Card
                      CybusGlassCard(
                        accentColor: theme.secondary,
                        enableBlur: allowBlur,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            InkWell(
                              onTap: () => setState(
                                  () => _showAllRules = !_showAllRules),
                              borderRadius: BorderRadius.circular(8),
                              child: Row(
                                children: <Widget>[
                                  Icon(Icons.menu_book_rounded,
                                      size: 18, color: theme.primary),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'How to Play',
                                      style: TextStyle(
                                        color: ArcadeColors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    _showAllRules
                                        ? Icons.keyboard_arrow_up_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    color: theme.primary,
                                  ),
                                ],
                              ),
                            ),
                            if (_showAllRules) ...<Widget>[
                              const SizedBox(height: 10),
                              ...List<Widget>.generate(meta.rules.length, (i) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Container(
                                        width: 20,
                                        height: 20,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: theme.primary
                                              .withValues(alpha: 0.2),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '${i + 1}',
                                          style: TextStyle(
                                            color: theme.primary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          meta.rules[i],
                                          style: const TextStyle(
                                            color: ArcadeColors.textSecondary,
                                            fontSize: 12.5,
                                            height: 1.38,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // OPTION 1: PASS & PLAY
                      _ModeOptionCard(
                        accent: theme.primary,
                        secondary: theme.secondary,
                        enableBlur: allowBlur,
                        icon: Icons.groups_rounded,
                        badge: 'OPTION 1 · SAME DEVICE',
                        title: 'PASS & PLAY',
                        subtitle:
                            'Play with friends or family by taking turns or sharing one screen.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (_supportedCounts().length > 1) ...<Widget>[
                              const Text(
                                'Players',
                                style: TextStyle(
                                  color: ArcadeColors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                children: _supportedCounts().map((count) {
                                  final selected = count == _playerCount;
                                  return ChoiceChip(
                                    label: Text('${count}P'),
                                    selected: selected,
                                    selectedColor:
                                        theme.primary.withValues(alpha: 0.25),
                                    labelStyle: TextStyle(
                                      color: selected
                                          ? theme.primary
                                          : ArcadeColors.textSecondary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    onSelected: (_) {
                                      ArcadeHaptics.tap(
                                          enabled: widget.cache.hapticsEnabled);
                                      setState(() => _playerCount = count);
                                    },
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 10),
                            ],
                            const Text(
                              'Player Names (tap to customize)',
                              style: TextStyle(
                                color: ArcadeColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: List<Widget>.generate(
                                _playerCount.clamp(1, 4),
                                (i) {
                                  final pColor = ArcadeColors.playerColor(
                                      i % ArcadeColors.playerColors.length);
                                  return ActionChip(
                                    avatar: CircleAvatar(
                                      backgroundColor: pColor,
                                      radius: 6,
                                    ),
                                    label: Text(_names[i]),
                                    backgroundColor: ArcadeColors.bgElevated,
                                    side: BorderSide(
                                        color: pColor.withValues(alpha: 0.45)),
                                    labelStyle: const TextStyle(
                                      color: ArcadeColors.textPrimary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    onPressed: () => _editPlayerName(i),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ArcadeButton(
                                label: 'START PASS & PLAY',
                                icon: Icons.play_arrow_rounded,
                                color: theme.primary,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () {
                                  widget.onStartGame(
                                    GameLaunchConfig(
                                      isPassAndPlay: true,
                                      playerCount: _playerCount,
                                      playerNames: _names,
                                      difficulty: _difficulty,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // OPTION 2: PLAY WITH BOT
                      _ModeOptionCard(
                        accent: theme.secondary,
                        secondary: theme.tertiary,
                        enableBlur: allowBlur,
                        icon: Icons.smart_toy_rounded,
                        badge: 'OPTION 2 · OFFLINE AI',
                        title: 'PLAY WITH BOT',
                        subtitle:
                            'Challenge CYBUS offline AI (${meta.defaultBotSeats <= 2 ? "1v1 Duel" : "You vs ${meta.defaultBotSeats - 1} AI Bots"}).',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Bot Difficulty',
                              style: TextStyle(
                                color: ArcadeColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: BotDifficulty.values.map((diff) {
                                final selected = _difficulty == diff;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: diff != BotDifficulty.superHard
                                          ? 8
                                          : 0,
                                    ),
                                    child: GestureDetector(
                                      onTap: () {
                                        ArcadeHaptics.tap(
                                            enabled:
                                                widget.cache.hapticsEnabled);
                                        setState(() => _difficulty = diff);
                                        widget.cache
                                            .setDifficultyFor(meta.id, diff);
                                      },
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 160),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? diff.color
                                                  .withValues(alpha: 0.22)
                                              : ArcadeColors.bgElevated,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: selected
                                                ? diff.color
                                                : ArcadeColors.borderSubtle,
                                            width: selected ? 1.8 : 1.0,
                                          ),
                                        ),
                                        child: Text(
                                          diff.label,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: selected
                                                ? diff.color
                                                : ArcadeColors.textSecondary,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _difficulty.description,
                              style: TextStyle(
                                color: _difficulty.color,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ArcadeButton(
                                label:
                                    'PLAY VS ${_difficulty.label.toUpperCase()} BOT',
                                icon: Icons.bolt_rounded,
                                color: theme.secondary,
                                foregroundColor: ArcadeColors.textPrimary,
                                hapticsEnabled: widget.cache.hapticsEnabled,
                                onPressed: () {
                                  widget.onStartGame(
                                    GameLaunchConfig(
                                      isPassAndPlay: false,
                                      playerCount: meta.defaultBotSeats,
                                      playerNames: _names,
                                      difficulty: _difficulty,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      },
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: ArcadeColors.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}

class _ModeOptionCard extends StatelessWidget {
  const _ModeOptionCard({
    required this.accent,
    required this.secondary,
    required this.enableBlur,
    required this.icon,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final Color accent;
  final Color secondary;
  final bool enableBlur;
  final IconData icon;
  final String badge;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CybusGlassCard(
      accentColor: accent,
      secondaryColor: secondary,
      enableBlur: enableBlur,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Icon(icon, color: accent, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      badge,
                      style: TextStyle(
                        color: accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            style: const TextStyle(
              color: ArcadeColors.textSecondary,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}
