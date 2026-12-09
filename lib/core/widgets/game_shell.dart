import 'package:flutter/material.dart';
import '../cache/game_cache_service.dart';
import '../models/game_meta.dart';
import '../theme/arcade_theme.dart';
import '../theme/game_themes.dart';
import '../utils/responsive.dart';
import 'ambient_backdrop.dart';
import 'arcade_button.dart';
import 'confetti_overlay.dart';
import 'cybus_branding.dart';
import 'game_artwork.dart';
import 'player_turn_hud.dart';

/// Unified multi-device responsive scaffold shared across all 105 CYBUS offline games.
class GameShell extends StatefulWidget {
  const GameShell({
    super.key,
    required this.meta,
    required this.activePlayer,
    required this.playerCount,
    required this.scores,
    required this.board,
    required this.onBack,
    required this.onRestart,
    this.cache,
    this.onChangeMode,
    this.onDifficultyChanged,
    this.difficulty,
    this.playerNames = const <String>[],
    this.onUndo,
    this.vsBot = false,
    this.onToggleBot,
    this.onChangePlayerCount,
    this.extraControl,
    this.eliminatedPlayers = const <int>{},
    this.scoreUnit = '',
    this.statusBanner,
    this.isFinished = false,
    this.winnerIndex,
    this.victorySummary = '',
    this.showVictoryOverlay = false,
    this.isNewHighScore = false,
    this.onDismissVictoryOverlay,
    this.onShowVictoryOverlay,
    this.elapsedSeconds = 0,
    this.moveCount = 0,
    this.hapticsEnabled = true,
  });

  final GameMeta meta;
  final int activePlayer;
  final int playerCount;
  final List<int> scores;
  final Widget board;
  final VoidCallback onBack;
  final VoidCallback onRestart;
  final AppCacheController? cache;
  final VoidCallback? onChangeMode;
  final ValueChanged<BotDifficulty>? onDifficultyChanged;
  final BotDifficulty? difficulty;
  final List<String> playerNames;
  final VoidCallback? onUndo;
  final bool vsBot;
  final VoidCallback? onToggleBot;
  final ValueChanged<int>? onChangePlayerCount;
  final Widget? extraControl;
  final Set<int> eliminatedPlayers;
  final String scoreUnit;
  final String? statusBanner;
  final bool isFinished;
  final int? winnerIndex;
  final String victorySummary;
  final bool showVictoryOverlay;
  final bool isNewHighScore;
  final VoidCallback? onDismissVictoryOverlay;
  final VoidCallback? onShowVictoryOverlay;
  final int elapsedSeconds;
  final int moveCount;
  final bool hapticsEnabled;

  @override
  State<GameShell> createState() => _GameShellState();
}

class _GameShellState extends State<GameShell> {
  bool _isPaused = false;

  GameMeta get meta => widget.meta;
  int get activePlayer => widget.activePlayer;
  int get playerCount => widget.playerCount;
  List<int> get scores => widget.scores;
  Widget get board => widget.board;
  VoidCallback get onBack => widget.onBack;
  VoidCallback get onRestart => widget.onRestart;
  AppCacheController? get cache => widget.cache;
  VoidCallback? get onChangeMode => widget.onChangeMode;
  ValueChanged<BotDifficulty>? get onDifficultyChanged =>
      widget.onDifficultyChanged;
  BotDifficulty? get difficulty => widget.difficulty;
  List<String> get playerNames => widget.playerNames;
  VoidCallback? get onUndo => widget.onUndo;
  bool get vsBot => widget.vsBot;
  VoidCallback? get onToggleBot => widget.onToggleBot;
  ValueChanged<int>? get onChangePlayerCount => widget.onChangePlayerCount;
  Widget? get extraControl => widget.extraControl;
  Set<int> get eliminatedPlayers => widget.eliminatedPlayers;
  String get scoreUnit => widget.scoreUnit;
  String? get statusBanner => widget.statusBanner;
  bool get isFinished => widget.isFinished;
  int? get winnerIndex => widget.winnerIndex;
  String get victorySummary => widget.victorySummary;
  bool get showVictoryOverlay => widget.showVictoryOverlay;
  bool get isNewHighScore => widget.isNewHighScore;
  VoidCallback? get onDismissVictoryOverlay => widget.onDismissVictoryOverlay;
  VoidCallback? get onShowVictoryOverlay => widget.onShowVictoryOverlay;
  int get elapsedSeconds => widget.elapsedSeconds;
  int get moveCount => widget.moveCount;
  bool get hapticsEnabled => widget.hapticsEnabled;

  void _openRulesSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    GameArtwork(gameId: meta.id, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            meta.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: ArcadeColors.textPrimary,
                            ),
                          ),
                          Text(
                            meta.subtitle,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: ArcadeColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                ...List<Widget>.generate(meta.rules.length, (i) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: meta.accentColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              color: meta.accentColor,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            meta.rules[i],
                            style: const TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontSize: 13.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openInGameSettings(BuildContext context) {
    final activeCache = cache;
    BotDifficulty pendingDifficulty =
        difficulty ?? activeCache?.difficultyFor(meta.id) ?? BotDifficulty.hard;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final soundOn = activeCache?.soundEnabled ?? true;
            final musicOn = activeCache?.musicEnabled ?? false;
            final vibOn = activeCache?.hapticsEnabled ?? hapticsEnabled;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.settings_rounded,
                          color: meta.accentColor,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Game Settings',
                            style: TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (meta.supportsBot) ...<Widget>[
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          const Text(
                            'Bot Difficulty',
                            style: TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          const Spacer(),
                          if (moveCount > 0 && !isFinished)
                            const Text(
                              'Applies to next match',
                              style: TextStyle(
                                color: ArcadeColors.amber,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: BotDifficulty.values.map((diff) {
                          final selected = pendingDifficulty == diff;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: diff != BotDifficulty.superHard ? 8 : 0,
                              ),
                              child: GestureDetector(
                                onTap: () {
                                  ArcadeHaptics.tap(enabled: vibOn);
                                  setSheetState(() => pendingDifficulty = diff);
                                  activeCache?.setDifficultyFor(meta.id, diff);
                                  onDifficultyChanged?.call(diff);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? diff.color.withValues(alpha: 0.22)
                                        : ArcadeColors.bgElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: selected
                                          ? diff.color
                                          : ArcadeColors.borderSubtle,
                                      width: selected ? 1.6 : 1.0,
                                    ),
                                  ),
                                  child: Text(
                                    diff.label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: selected
                                          ? diff.color
                                          : ArcadeColors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (activeCache != null)
                      AnimatedBuilder(
                        animation: activeCache,
                        builder: (context, _) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                activeColor: ArcadeColors.cyan,
                                title: const Text(
                                  'Sound Effects',
                                  style: TextStyle(
                                    color: ArcadeColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                value: activeCache.soundEnabled,
                                onChanged: activeCache.setSoundEnabled,
                              ),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                activeColor: ArcadeColors.violet,
                                title: const Text(
                                  'Background Music',
                                  style: TextStyle(
                                    color: ArcadeColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                value: activeCache.musicEnabled,
                                onChanged: activeCache.setMusicEnabled,
                              ),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                activeColor: ArcadeColors.emerald,
                                title: const Text(
                                  'Vibration / Haptics',
                                  style: TextStyle(
                                    color: ArcadeColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                value: activeCache.hapticsEnabled,
                                onChanged: activeCache.setHapticsEnabled,
                              ),
                            ],
                          );
                        },
                      )
                    else
                      Text(
                        'Audio: ${soundOn ? "On" : "Off"} · Music: ${musicOn ? "On" : "Off"}',
                        style: const TextStyle(color: ArcadeColors.textSecondary),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: ArcadeButton(
                            label: 'RESTART',
                            icon: Icons.refresh_rounded,
                            color: ArcadeColors.amber,
                            outlined: true,
                            compact: true,
                            hapticsEnabled: vibOn,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              onRestart();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ArcadeButton(
                            label: 'EXIT TO CYBUS',
                            icon: Icons.home_rounded,
                            color: ArcadeColors.coral,
                            outlined: true,
                            compact: true,
                            hapticsEnabled: vibOn,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              onBack();
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildModeControls() {
    final chips = <Widget>[];

    if (vsBot && difficulty != null) {
      chips.add(
        _ModeToggleChip(
          icon: Icons.smart_toy_rounded,
          label: 'Bot · ${difficulty!.label}',
          color: difficulty!.color,
          onTap: () {
            if (onToggleBot != null) {
              ArcadeHaptics.tap(enabled: hapticsEnabled);
              onToggleBot!();
            }
          },
        ),
      );
    } else if (meta.supportsBot && onToggleBot != null) {
      chips.add(
        _ModeToggleChip(
          icon: vsBot ? Icons.smart_toy_rounded : Icons.groups_rounded,
          label: vsBot ? 'vs Bot' : 'Pass & Play',
          color: vsBot ? ArcadeColors.amber : ArcadeColors.cyan,
          onTap: () {
            ArcadeHaptics.tap(enabled: hapticsEnabled);
            onToggleBot!();
          },
        ),
      );
    }

    if (meta.maxPlayers > meta.minPlayers &&
        onChangePlayerCount != null &&
        !vsBot) {
      chips.add(
        Container(
          decoration: BoxDecoration(
            color: ArcadeColors.bgElevated,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: ArcadeColors.borderSubtle),
          ),
          padding: const EdgeInsets.all(2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List<Widget>.generate(
              (meta.maxPlayers - meta.minPlayers + 1).clamp(1, 4),
              (idx) {
                final count = meta.minPlayers + idx;
                final selected = count == playerCount;
                return GestureDetector(
                  onTap: () {
                    if (!selected) {
                      ArcadeHaptics.tap(enabled: hapticsEnabled);
                      onChangePlayerCount!(count);
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? meta.accentColor.withValues(alpha: 0.24)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${count}P',
                      style: TextStyle(
                        color: selected
                            ? meta.accentColor
                            : ArcadeColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    if (extraControl != null) {
      chips.add(extraControl!);
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }

  Widget _buildActionBar(BuildContext context, {bool compact = false}) {
    final gap = compact ? 4.0 : 6.0;
    return Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: <Widget>[
        if (onUndo != null) ...<Widget>[
          ArcadeIconPill(
            icon: Icons.undo_rounded,
            tooltip: 'Undo move',
            enabled: !isFinished,
            onTap: () {
              ArcadeHaptics.tap(enabled: hapticsEnabled);
              onUndo?.call();
            },
          ),
          SizedBox(width: gap),
        ],
        if (!compact) ...<Widget>[
          ArcadeIconPill(
            icon: Icons.refresh_rounded,
            tooltip: 'Restart',
            color: ArcadeColors.coral,
            onTap: () {
              ArcadeHaptics.medium(enabled: hapticsEnabled);
              onRestart();
            },
          ),
          SizedBox(width: gap),
        ],
        ArcadeIconPill(
          icon: Icons.pause_rounded,
          tooltip: 'Pause Game',
          color: ArcadeColors.amber,
          onTap: () {
            ArcadeHaptics.tap(enabled: hapticsEnabled);
            setState(() => _isPaused = true);
          },
        ),
        if (!compact) ...<Widget>[
          SizedBox(width: gap),
          ArcadeIconPill(
            icon: Icons.help_outline_rounded,
            tooltip: 'How to play',
            color: meta.accentColor,
            onTap: () => _openRulesSheet(context),
          ),
        ],
        SizedBox(width: gap),
        ArcadeIconPill(
          icon: Icons.settings_rounded,
          tooltip: 'Game Settings',
          onTap: () => _openInGameSettings(context),
        ),
        if (isFinished &&
            !showVictoryOverlay &&
            onShowVictoryOverlay != null) ...<Widget>[
          const SizedBox(width: 6),
          ArcadeIconPill(
            icon: Icons.emoji_events_rounded,
            tooltip: 'Show result',
            color: ArcadeColors.amber,
            onTap: onShowVictoryOverlay,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = GameThemes.of(meta.id);
    final activeColor = ArcadeColors.playerColor(
        activePlayer % ArcadeColors.playerColors.length);
    final metrics = ResponsiveMetrics.of(context);
    final animateBg = cache?.animationsEnabled ?? true;

    return Scaffold(
      body: AmbientBackdrop(
        primaryGlow: Color.lerp(theme.primary, activeColor, 0.35)!,
        secondaryGlow: theme.secondary,
        bgTop: theme.bgTop,
        bgBottom: theme.bgBottom,
        patternStyle: theme.pattern,
        patternAngle: theme.patternAngle,
        animate: animateBg,
        child: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (metrics.useSideHud)
                _buildWideLayout(context, metrics)
              else
                _buildPortraitLayout(context, metrics),
              if (_isPaused) _buildPauseOverlay(context, theme),
              if (showVictoryOverlay && isFinished)
                VictoryOverlay(
                  winnerIndex: winnerIndex,
                  vsBot: vsBot,
                  playerCount: playerCount,
                  scores: scores,
                  summary: victorySummary,
                  playerNames: playerNames,
                  isNewHighScore: isNewHighScore,
                  hapticsEnabled: hapticsEnabled,
                  onRematch: () {
                    setState(() => _isPaused = false);
                    onRestart();
                  },
                  onChangeMode: onChangeMode,
                  onExit: onBack,
                  onInspectBoard: onDismissVictoryOverlay ?? () {},
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPauseOverlay(BuildContext context, GameVisualTheme theme) {
    final allowBlur = cache?.blurEnabled ?? false;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: CybusGlassCard(
            accentColor: theme.primary,
            secondaryColor: theme.secondary,
            enableBlur: allowBlur,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    GameArtwork(gameId: meta.id, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'PAUSED',
                            style: TextStyle(
                              color: theme.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.4,
                            ),
                          ),
                          Text(
                            meta.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                const SizedBox(height: 18),
                ArcadeButton(
                  label: 'RESUME MATCH',
                  icon: Icons.play_arrow_rounded,
                  color: theme.primary,
                  hapticsEnabled: hapticsEnabled,
                  onPressed: () => setState(() => _isPaused = false),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ArcadeButton(
                        label: 'HOW TO PLAY',
                        icon: Icons.help_outline_rounded,
                        color: ArcadeColors.violet,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: hapticsEnabled,
                        onPressed: () {
                          setState(() => _isPaused = false);
                          _openRulesSheet(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ArcadeButton(
                        label: 'SETTINGS',
                        icon: Icons.settings_rounded,
                        color: ArcadeColors.cyan,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: hapticsEnabled,
                        onPressed: () {
                          setState(() => _isPaused = false);
                          _openInGameSettings(context);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ArcadeButton(
                        label: 'RESTART',
                        icon: Icons.refresh_rounded,
                        color: ArcadeColors.amber,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: hapticsEnabled,
                        onPressed: () {
                          setState(() => _isPaused = false);
                          onRestart();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ArcadeButton(
                        label: 'EXIT GAME',
                        icon: Icons.home_rounded,
                        color: ArcadeColors.coral,
                        outlined: true,
                        compact: true,
                        hapticsEnabled: hapticsEnabled,
                        onPressed: onBack,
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

  Widget _buildPortraitLayout(
      BuildContext context, ResponsiveMetrics metrics) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.horizontalPadding,
        vertical: 10,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              ArcadeIconPill(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back to Games',
                onTap: () {
                  ArcadeHaptics.tap(enabled: hapticsEnabled);
                  onBack();
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      meta.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Move $moveCount · ${formatDurationCompact(elapsedSeconds)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ArcadeColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _buildActionBar(context, compact: true),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: _buildModeControls(),
          ),
          const SizedBox(height: 8),
          PlayerTurnHud(
            playerCount: playerCount,
            activePlayer: activePlayer,
            scores: scores,
            vsBot: vsBot,
            difficulty: difficulty,
            playerNames: playerNames,
            eliminatedPlayers: eliminatedPlayers,
            scoreUnit: scoreUnit,
            statusBanner: statusBanner,
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Center(child: board),
          ),
        ],
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context, ResponsiveMetrics metrics) {
    final sideWidth = (metrics.size.width * 0.31).clamp(250.0, 340.0);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.horizontalPadding,
        vertical: 12,
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: sideWidth,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: ArcadeColors.bgSurface.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: ArcadeColors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      ArcadeIconPill(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back to Games',
                        onTap: () {
                          ArcadeHaptics.tap(enabled: hapticsEnabled);
                          onBack();
                        },
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Move $moveCount · ${formatDurationCompact(elapsedSeconds)} · Offline',
                    style: const TextStyle(
                      color: ArcadeColors.textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildModeControls(),
                  const SizedBox(height: 14),
                  Expanded(
                    child: SingleChildScrollView(
                      child: PlayerTurnHud(
                        playerCount: playerCount,
                        activePlayer: activePlayer,
                        scores: scores,
                        vsBot: vsBot,
                        difficulty: difficulty,
                        playerNames: playerNames,
                        eliminatedPlayers: eliminatedPlayers,
                        scoreUnit: scoreUnit,
                        statusBanner: statusBanner,
                        vertical: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildActionBar(context),
                ],
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Center(child: board),
          ),
        ],
      ),
    );
  }
}

class _ModeToggleChip extends StatelessWidget {
  const _ModeToggleChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: color.withValues(alpha: 0.48)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
