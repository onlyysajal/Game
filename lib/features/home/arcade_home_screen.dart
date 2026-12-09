import 'package:flutter/material.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../core/theme/arcade_theme.dart';
import '../../core/theme/game_themes.dart';
import '../../core/update/app_update_service.dart';
import '../../core/utils/responsive.dart';
import '../../core/widgets/ambient_backdrop.dart';
import '../../core/widgets/arcade_button.dart';
import '../../core/widgets/cybus_branding.dart';
import '../../core/widgets/game_artwork.dart';
import 'game_launcher.dart';
import 'history_sheet.dart';

enum CybusTab { discover, library, favorites, profile }

/// Full-screen CYBUS Gaming Platform hub with Discover, Library, Favorites & Profile tabs.
class ArcadeHomeScreen extends StatefulWidget {
  const ArcadeHomeScreen({
    super.key,
    required this.cache,
    this.updateController,
    this.disableAutoUpdateCheck = false,
  });

  final AppCacheController cache;
  final AppUpdateController? updateController;
  final bool disableAutoUpdateCheck;

  @override
  State<ArcadeHomeScreen> createState() => _ArcadeHomeScreenState();
}

class _ArcadeHomeScreenState extends State<ArcadeHomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  late final AppUpdateController _updater;
  late final bool _ownsUpdater;

  CybusTab _activeTab = CybusTab.discover;
  GameCategory? _selectedCategory;
  String _searchQuery = '';
  bool _didCheckAutoResume = false;
  bool _sortAlpha = false;

  static const List<GameId> _featuredIds = <GameId>[
    GameId.chess,
    GameId.chainReaction,
    GameId.ludo,
    GameId.miniGolf,
    GameId.spaceInvaders,
    GameId.blackjack,
  ];

  @override
  void initState() {
    super.initState();
    _ownsUpdater = widget.updateController == null;
    _updater = widget.updateController ?? AppUpdateController(cache: widget.cache);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeAutoResume();
      final isFlutterTest =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!widget.disableAutoUpdateCheck &&
          (!isFlutterTest || widget.updateController != null)) {
        _updater.checkForUpdates(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    if (_ownsUpdater) {
      _updater.dispose();
    }
    super.dispose();
  }

  void _maybeAutoResume() {
    if (_didCheckAutoResume || !mounted) return;
    _didCheckAutoResume = true;
    final snap = widget.cache.lastPlayedSnapshot;
    if (widget.cache.autoResumeLastGame && snap != null && !snap.isFinished) {
      launchArcadeGame(
        context,
        gameId: snap.gameId,
        cache: widget.cache,
        skipModeScreenOnResume: true,
      );
    }
  }

  List<GameMeta> get _filteredGames {
    final q = _searchQuery.trim().toLowerCase();
    final list = GameCatalog.all.where((meta) {
      if (_selectedCategory != null && meta.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return meta.title.toLowerCase().contains(q) ||
          meta.subtitle.toLowerCase().contains(q) ||
          meta.category.label.toLowerCase().contains(q) ||
          meta.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();
    if (_sortAlpha) {
      list.sort((a, b) => a.title.compareTo(b.title));
    }
    return list;
  }

  List<GameMeta> get _popularGames {
    final list = GameCatalog.all.where((m) => m.isPopular).toList();
    list.sort((a, b) {
      final playsB = widget.cache.statsFor(b.id).plays;
      final playsA = widget.cache.statsFor(a.id).plays;
      return playsB.compareTo(playsA);
    });
    return list.take(12).toList();
  }

  List<GameId> get _recentlyPlayedIds {
    final seen = <GameId>{};
    final result = <GameId>[];
    for (final entry in widget.cache.history) {
      if (seen.add(entry.gameId)) {
        result.add(entry.gameId);
      }
      if (result.length >= 10) break;
    }
    return result;
  }

  void _openHistorySheet() {
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => HistorySheet(
        cache: widget.cache,
        onSelectGame: (id, {bool forceFresh = false}) {
          launchArcadeGame(
            context,
            gameId: id,
            cache: widget.cache,
            forceFresh: forceFresh,
          );
        },
      ),
    );
  }

  void _openSettingsSheet() {
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: widget.cache,
          builder: (context, _) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'CYBUS Preferences',
                      style: TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeColor: ArcadeColors.cyan,
                      title: const Text(
                        'Sound Effects',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      value: widget.cache.soundEnabled,
                      onChanged: widget.cache.setSoundEnabled,
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeColor: ArcadeColors.violet,
                      title: const Text(
                        'Ambient Music',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      value: widget.cache.musicEnabled,
                      onChanged: widget.cache.setMusicEnabled,
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeColor: ArcadeColors.emerald,
                      title: const Text(
                        'Vibration / Haptics',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      value: widget.cache.hapticsEnabled,
                      onChanged: widget.cache.setHapticsEnabled,
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeColor: ArcadeColors.amber,
                      title: const Text(
                        'Auto-Resume Unfinished Game',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: const Text(
                        'Re-open your unfinished match directly on startup',
                        style: TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      value: widget.cache.autoResumeLastGame,
                      onChanged: widget.cache.setAutoResumeLastGame,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Graphics & Performance Mode',
                      style: TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: PerformanceTier.values.map((tier) {
                        final selected = widget.cache.performanceTier == tier;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                                right: tier != PerformanceTier.lite ? 8 : 0),
                            child: ChoiceChip(
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(tier.label,
                                    textAlign: TextAlign.center),
                              ),
                              selected: selected,
                              onSelected: (_) =>
                                  widget.cache.setPerformanceTier(tier),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await widget.cache.clearAllHistoryAndSnapshots();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: ArcadeColors.coral),
                        label: const Text(
                          'Clear Local Saved Progress',
                          style: TextStyle(color: ArcadeColors.coral),
                        ),
                      ),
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

  Future<void> _editProfileDialog() async {
    final controller = TextEditingController(text: widget.cache.playerHandle);
    int selectedAvatar = widget.cache.playerAvatarId;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Customize CYBUS Profile'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                    controller: controller,
                    maxLength: 16,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Player Handle',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Select Cyber Avatar',
                    style: TextStyle(
                      color: ArcadeColors.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: List<Widget>.generate(12, (id) {
                      final isPicked = selectedAvatar == id;
                      return GestureDetector(
                        onTap: () => setDialogState(() => selectedAvatar = id),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isPicked
                                  ? ArcadeColors.cyan
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: CybusAvatar(avatarId: id, size: 42),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  await widget.cache.setPlayerProfile(
                    handle: controller.text.trim(),
                    avatarId: selectedAvatar,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save Profile'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
  }

  Future<void> _editFeedUrlDialog() async {
    final controller = TextEditingController(text: widget.cache.manifestUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Official Update Feed'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'HTTPS Release Manifest URL',
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              widget.cache.setManifestUrl(AppCacheController.defaultManifestUrl);
              Navigator.of(ctx).pop();
            },
            child: const Text('Reset Default'),
          ),
          FilledButton(
            onPressed: () {
              widget.cache.setManifestUrl(controller.text.trim());
              Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
  }

  void _openGame(GameId id, {bool skipModeOnResume = false}) {
    ArcadeHaptics.tap(enabled: widget.cache.hapticsEnabled);
    launchArcadeGame(
      context,
      gameId: id,
      cache: widget.cache,
      skipModeScreenOnResume: skipModeOnResume,
    );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = ResponsiveMetrics.of(context);
    final isWide = metrics.size.width >= 780;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[widget.cache, _updater]),
      builder: (context, _) {
        final content = SafeArea(
          child: switch (_activeTab) {
            CybusTab.discover => _buildDiscoverBody(metrics),
            CybusTab.library => _buildLibraryBody(metrics),
            CybusTab.favorites => _buildFavoritesBody(metrics),
            CybusTab.profile => _buildProfileBody(metrics),
          },
        );

        return Scaffold(
          body: AmbientBackdrop(
            primaryGlow: ArcadeColors.cyan,
            secondaryGlow: ArcadeColors.magenta,
            patternStyle: GamePatternStyle.hexMesh,
            animate: widget.cache.animationsEnabled,
            child: isWide
                ? Row(
                    children: <Widget>[
                      _CybusSideRail(
                        activeTab: _activeTab,
                        favoritesCount: widget.cache.favorites.length,
                        hasUpdate: _updater.shouldShowBanner,
                        onSelect: (tab) => setState(() => _activeTab = tab),
                      ),
                      const VerticalDivider(
                        width: 1,
                        color: ArcadeColors.borderSubtle,
                      ),
                      Expanded(child: content),
                    ],
                  )
                : content,
          ),
          bottomNavigationBar: isWide
              ? null
              : _CybusBottomBar(
                  activeTab: _activeTab,
                  favoritesCount: widget.cache.favorites.length,
                  hasUpdate: _updater.shouldShowBanner,
                  onSelect: (tab) => setState(() => _activeTab = tab),
                ),
        );
      },
    );
  }

  // ==================== TAB 1: DISCOVER ====================
  Widget _buildDiscoverBody(ResponsiveMetrics metrics) {
    final filtered = _filteredGames;
    final lastGameId = widget.cache.lastPlayedGameId;
    final recentIds = _recentlyPlayedIds;
    final popular = _popularGames;
    final recommended = widget.cache.recommendedGames(GameCatalog.all);
    final recentAdded = widget.cache.recentlyAddedGames;
    final crossAxis = metrics.gridColumns;
    final showCuratedSections =
        _searchQuery.trim().isEmpty && _selectedCategory == null;

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            metrics.horizontalPadding,
            14,
            metrics.horizontalPadding,
            8,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // Top CYBUS header row
                    _buildTopHeader(),
                    const SizedBox(height: 14),

                    // Automatic Update Banner (only shown when update available & not dismissed)
                    if (_updater.shouldShowBanner) ...<Widget>[
                      _UpdateBannerCard(
                        updater: _updater,
                        onOpenCenter: () =>
                            setState(() => _activeTab = CybusTab.profile),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Search Bar
                    _buildSearchBar(),
                    const SizedBox(height: 12),

                    // Category Filter Chips
                    _buildCategoryFilterRow(),
                    const SizedBox(height: 18),

                    if (showCuratedSections) ...<Widget>[
                      // Continue Playing Card
                      if (lastGameId != null) ...<Widget>[
                        _buildSectionHeading(
                          'CONTINUE PLAYING',
                          ArcadeColors.amber,
                          trailing: '${widget.cache.history.length} logs',
                        ),
                        const SizedBox(height: 8),
                        _ContinuePlayingCard(
                          meta: GameCatalog.byId(lastGameId),
                          snapshot: widget.cache.snapshotFor(lastGameId),
                          stats: widget.cache.statsFor(lastGameId),
                          enableBlur: widget.cache.blurEnabled,
                          onResume: () => _openGame(
                            lastGameId,
                            skipModeOnResume:
                                widget.cache.snapshotFor(lastGameId) != null &&
                                    !widget.cache
                                        .snapshotFor(lastGameId)!
                                        .isFinished,
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // Featured Games Showcase
                      _buildSectionHeading(
                        'FEATURED ARENA',
                        ArcadeColors.cyan,
                        trailing: 'Unique themes & AI',
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 152,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _featuredIds.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 12),
                          itemBuilder: (context, idx) {
                            final id = _featuredIds[idx];
                            return SizedBox(
                              width: 286,
                              child: _HoverableTapWrapper(
                                onTap: () => _openGame(id),
                                child: GameCoverBanner(
                                  gameId: id,
                                  height: 152,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Popular Games Strip
                      _buildSectionHeading(
                        'POPULAR GAMES',
                        ArcadeColors.magenta,
                        trailing: 'Top offline hits',
                      ),
                      const SizedBox(height: 10),
                      _HorizontalGameStrip(
                        ids: popular.map((e) => e.id).toList(),
                        cache: widget.cache,
                        onTapGame: _openGame,
                      ),
                      const SizedBox(height: 18),

                      // Recommended For You
                      _buildSectionHeading(
                        'RECOMMENDED FOR YOU',
                        ArcadeColors.emerald,
                        trailing: 'Tailored offline',
                      ),
                      const SizedBox(height: 10),
                      _HorizontalGameStrip(
                        ids: recommended,
                        cache: widget.cache,
                        onTapGame: _openGame,
                      ),
                      const SizedBox(height: 18),

                      // Recently Added Highlights
                      _buildSectionHeading(
                        'RECENTLY ADDED',
                        ArcadeColors.violet,
                        trailing: 'Remastered visuals',
                      ),
                      const SizedBox(height: 10),
                      _HorizontalGameStrip(
                        ids: recentAdded,
                        cache: widget.cache,
                        onTapGame: _openGame,
                      ),
                      const SizedBox(height: 18),

                      // Recently Played
                      if (recentIds.isNotEmpty) ...<Widget>[
                        _buildSectionHeading(
                          'RECENTLY PLAYED',
                          ArcadeColors.electricBlue,
                        ),
                        const SizedBox(height: 10),
                        _HorizontalGameStrip(
                          ids: recentIds,
                          cache: widget.cache,
                          onTapGame: _openGame,
                        ),
                        const SizedBox(height: 18),
                      ],
                    ],

                    _buildSectionHeading(
                      _selectedCategory == null
                          ? 'ALL GAMES (${filtered.length})'
                          : '${_selectedCategory!.label.toUpperCase()} (${filtered.length})',
                      _selectedCategory?.color ?? ArcadeColors.textPrimary,
                      trailing: _searchQuery.isNotEmpty
                          ? 'Matching "$_searchQuery"'
                          : 'Tap any game to launch',
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            metrics.horizontalPadding,
            0,
            metrics.horizontalPadding,
            28,
          ),
          sliver: SliverCenterMaxWidthGrid(
            crossAxisCount: crossAxis,
            games: filtered,
            cache: widget.cache,
            onTapGame: _openGame,
          ),
        ),
      ],
    );
  }

  // ==================== TAB 2: LIBRARY ====================
  Widget _buildLibraryBody(ResponsiveMetrics metrics) {
    final filtered = _filteredGames;
    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            metrics.horizontalPadding,
            14,
            metrics.horizontalPadding,
            12,
          ),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Text(
                            'CYBUS Game Library',
                            style: TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        FilterChip(
                          label: Text(_sortAlpha ? 'A-Z' : 'Curated'),
                          avatar: Icon(
                            _sortAlpha
                                ? Icons.sort_by_alpha_rounded
                                : Icons.auto_awesome_rounded,
                            size: 16,
                            color: ArcadeColors.cyan,
                          ),
                          selected: _sortAlpha,
                          onSelected: (v) => setState(() => _sortAlpha = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildSearchBar(),
                    const SizedBox(height: 12),
                    _buildCategoryFilterRow(),
                    const SizedBox(height: 14),
                    _buildSectionHeading(
                      '${filtered.length} OFFLINE TITLES READY',
                      ArcadeColors.cyan,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            metrics.horizontalPadding,
            0,
            metrics.horizontalPadding,
            28,
          ),
          sliver: SliverCenterMaxWidthGrid(
            crossAxisCount: metrics.gridColumns,
            games: filtered,
            cache: widget.cache,
            onTapGame: _openGame,
          ),
        ),
      ],
    );
  }

  // ==================== TAB 3: FAVORITES & HISTORY ====================
  Widget _buildFavoritesBody(ResponsiveMetrics metrics) {
    final favMetas = widget.cache.favorites.map(GameCatalog.byId).toList();
    final activeSnapshots = widget.cache.snapshots.values
        .where((s) => !s.isFinished && s.moveCount > 0)
        .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(
        metrics.horizontalPadding,
        14,
        metrics.horizontalPadding,
        28,
      ),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Favorites & Saved Matches',
                        style: TextStyle(
                          color: ArcadeColors.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    ArcadeIconPill(
                      icon: Icons.history_rounded,
                      tooltip: 'Full History Log',
                      onTap: _openHistorySheet,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildSectionHeading(
                  'FAVORITE GAMES (${favMetas.length})',
                  ArcadeColors.magenta,
                ),
                const SizedBox(height: 10),
                if (favMetas.isEmpty)
                  CybusGlassCard(
                    accentColor: ArcadeColors.magenta,
                    enableBlur: widget.cache.blurEnabled,
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.favorite_border_rounded,
                            color: ArcadeColors.magenta, size: 28),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Text(
                            'No favorites yet. Tap the heart icon on any game card or launch screen to pin your top games here.',
                            style: TextStyle(
                              color: ArcadeColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: favMetas.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: metrics.gridColumns,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: metrics.gridColumns >= 3 ? 1.05 : 0.96,
                    ),
                    itemBuilder: (context, i) => _GameGridCard(
                      meta: favMetas[i],
                      stats: widget.cache.statsFor(favMetas[i].id),
                      isFavorite: true,
                      hasResume:
                          widget.cache.snapshotFor(favMetas[i].id) != null &&
                              !widget.cache
                                  .snapshotFor(favMetas[i].id)!
                                  .isFinished,
                      onToggleFavorite: () =>
                          widget.cache.toggleFavorite(favMetas[i].id),
                      onTap: () => _openGame(favMetas[i].id),
                    ),
                  ),
                const SizedBox(height: 22),
                _buildSectionHeading(
                  'IN-PROGRESS SAVES (${activeSnapshots.length})',
                  ArcadeColors.amber,
                ),
                const SizedBox(height: 10),
                if (activeSnapshots.isEmpty)
                  const Text(
                    'No paused matches waiting right now.',
                    style: TextStyle(color: ArcadeColors.textMuted, fontSize: 13),
                  )
                else
                  ...activeSnapshots.map((snap) {
                    final meta = GameCatalog.byId(snap.gameId);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ContinuePlayingCard(
                        meta: meta,
                        snapshot: snap,
                        stats: widget.cache.statsFor(meta.id),
                        enableBlur: widget.cache.blurEnabled,
                        onResume: () =>
                            _openGame(meta.id, skipModeOnResume: true),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==================== TAB 4: PROFILE, ACHIEVEMENTS & UPDATER ====================
  Widget _buildProfileBody(ResponsiveMetrics metrics) {
    final achievements = widget.cache.achievements;
    final unlockedCount = achievements.where((a) => a.unlocked).length;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        metrics.horizontalPadding,
        14,
        metrics.horizontalPadding,
        28,
      ),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Gamer Profile Banner
                CybusGlassCard(
                  accentColor: ArcadeColors.cyan,
                  secondaryColor: ArcadeColors.magenta,
                  enableBlur: widget.cache.blurEnabled,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          CybusAvatar(
                            avatarId: widget.cache.playerAvatarId,
                            size: 68,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  widget.cache.playerHandle,
                                  style: const TextStyle(
                                    color: ArcadeColors.textPrimary,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: ArcadeColors.cyan
                                            .withValues(alpha: 0.18),
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        widget.cache.playerTitle,
                                        style: const TextStyle(
                                          color: ArcadeColors.cyan,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      CybusAvatar.avatarNames[
                                          widget.cache.playerAvatarId %
                                              CybusAvatar.avatarNames.length],
                                      style: const TextStyle(
                                        color: ArcadeColors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton.filledTonal(
                            onPressed: _editProfileDialog,
                            icon: const Icon(Icons.edit_rounded),
                            tooltip: 'Edit Profile',
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: <Widget>[
                          _ProfileStat(
                            label: 'MATCHES',
                            value: '${widget.cache.totalPlays}',
                            color: ArcadeColors.cyan,
                          ),
                          _ProfileStat(
                            label: 'VICTORIES',
                            value: '${widget.cache.totalWins}',
                            color: ArcadeColors.emerald,
                          ),
                          _ProfileStat(
                            label: 'BEST SCORE',
                            value: '${widget.cache.bestOverallScore}',
                            color: ArcadeColors.amber,
                          ),
                          _ProfileStat(
                            label: 'EXPLORED',
                            value: '${widget.cache.distinctGamesPlayed}/105',
                            color: ArcadeColors.magenta,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Achievements Section
                _buildSectionHeading(
                  'ACHIEVEMENTS ($unlockedCount/${achievements.length})',
                  ArcadeColors.gold,
                ),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: achievements.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: metrics.size.width >= 720 ? 3 : 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 96,
                  ),
                  itemBuilder: (context, idx) {
                    final a = achievements[idx];
                    final col = a.unlocked
                        ? ArcadeColors.gold
                        : ArcadeColors.textMuted;
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: a.unlocked
                              ? ArcadeColors.gold.withValues(alpha: 0.55)
                              : ArcadeColors.borderSubtle,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: col.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(
                              a.unlocked
                                  ? Icons.emoji_events_rounded
                                  : Icons.lock_outline_rounded,
                              color: col,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Text(
                                  a.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: a.unlocked
                                        ? ArcadeColors.textPrimary
                                        : ArcadeColors.textSecondary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  a.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: ArcadeColors.textMuted,
                                    fontSize: 10.5,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(
                                  value: (a.progress / a.target).clamp(0.0, 1.0),
                                  minHeight: 4,
                                  backgroundColor: ArcadeColors.bgElevated,
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(col),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 20),

                // Performance & Controls
                _buildSectionHeading(
                  'DEVICE PERFORMANCE & AUDIO',
                  ArcadeColors.emerald,
                ),
                const SizedBox(height: 10),
                CybusGlassCard(
                  accentColor: ArcadeColors.emerald,
                  enableBlur: widget.cache.blurEnabled,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: PerformanceTier.values.map((tier) {
                          final selected = widget.cache.performanceTier == tier;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                  right: tier != PerformanceTier.lite ? 8 : 0),
                              child: GestureDetector(
                                onTap: () =>
                                    widget.cache.setPerformanceTier(tier),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? ArcadeColors.emerald
                                            .withValues(alpha: 0.2)
                                        : ArcadeColors.bgElevated,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selected
                                          ? ArcadeColors.emerald
                                          : ArcadeColors.borderSubtle,
                                    ),
                                  ),
                                  child: Column(
                                    children: <Widget>[
                                      Text(
                                        tier.label,
                                        style: TextStyle(
                                          color: selected
                                              ? ArcadeColors.emerald
                                              : ArcadeColors.textPrimary,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tier.description,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: ArcadeColors.textMuted,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _openSettingsSheet,
                          icon: const Icon(Icons.tune_rounded),
                          label: const Text('All Audio & Cache Preferences'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Official CYBUS App Update Center
                _buildSectionHeading(
                  'APP UPDATES & VERSION',
                  ArcadeColors.cyan,
                ),
                const SizedBox(height: 10),
                _UpdateCenterCard(
                  updater: _updater,
                  lastCheckIso: widget.cache.lastUpdateCheckIso,
                  onEditFeedUrl: _editFeedUrlDialog,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeader() {
    final compact = MediaQuery.sizeOf(context).width < 460;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(
              child: CybusLogo(
                size: 42,
                subtitle: '105 OFFLINE GAMES · AI READY',
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => setState(() => _activeTab = CybusTab.profile),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 5 : 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: ArcadeColors.bgSurface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: ArcadeColors.cyan.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    CybusAvatar(
                      avatarId: widget.cache.playerAvatarId,
                      size: 26,
                    ),
                    if (!compact) ...<Widget>[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          widget.cache.playerHandle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            ArcadeIconPill(
              icon: Icons.history_rounded,
              tooltip: 'Play History',
              onTap: _openHistorySheet,
            ),
            const SizedBox(width: 6),
            ArcadeIconPill(
              icon: Icons.settings_rounded,
              tooltip: 'Preferences',
              onTap: _openSettingsSheet,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: ArcadeColors.cyan.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: ArcadeColors.cyan.withValues(alpha: 0.4),
                ),
              ),
              child: const Text(
                'PASS & PLAY',
                style: TextStyle(
                  color: ArcadeColors.cyan,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: ArcadeColors.magenta.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: ArcadeColors.magenta.withValues(alpha: 0.35),
                ),
              ),
              child: const Text(
                'OFFLINE ARENA',
                style: TextStyle(
                  color: ArcadeColors.magenta,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: ArcadeColors.bgSurface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ArcadeColors.borderSubtle),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _searchQuery = v),
        style: const TextStyle(
          color: ArcadeColors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: 'Search 105 games (e.g. Chess, Pool, Word, 2048)...',
          hintStyle: const TextStyle(
            color: ArcadeColors.textMuted,
            fontSize: 13.5,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: ArcadeColors.cyan,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(
                    Icons.clear_rounded,
                    color: ArcadeColors.textSecondary,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryFilterRow() {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          _CategoryFilterChip(
            label: 'All (105)',
            color: ArcadeColors.cyan,
            selected: _selectedCategory == null,
            onTap: () => setState(() => _selectedCategory = null),
          ),
          ...GameCategory.values.map(
            (cat) => Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _CategoryFilterChip(
                label: cat.label,
                color: cat.color,
                selected: _selectedCategory == cat,
                onTap: () => setState(() => _selectedCategory =
                    _selectedCategory == cat ? null : cat),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeading(String title, Color accent, {String? trailing}) {
    return Row(
      children: <Widget>[
        Container(
          width: 4,
          height: 14,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.3,
            ),
          ),
        ),
        if (trailing != null) ...<Widget>[
          const SizedBox(width: 8),
          Flexible(
            flex: 0,
            child: Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ArcadeColors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CybusBottomBar extends StatelessWidget {
  const _CybusBottomBar({
    required this.activeTab,
    required this.favoritesCount,
    required this.hasUpdate,
    required this.onSelect,
  });

  final CybusTab activeTab;
  final int favoritesCount;
  final bool hasUpdate;
  final ValueChanged<CybusTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: activeTab.index,
      backgroundColor: ArcadeColors.bgSurface.withValues(alpha: 0.96),
      indicatorColor: ArcadeColors.cyan.withValues(alpha: 0.2),
      onDestinationSelected: (i) => onSelect(CybusTab.values[i]),
      destinations: <NavigationDestination>[
        const NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          selectedIcon: Icon(Icons.explore_rounded, color: ArcadeColors.cyan),
          label: 'Discover',
        ),
        const NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded, color: ArcadeColors.cyan),
          label: 'Library',
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: favoritesCount > 0,
            label: Text('$favoritesCount'),
            child: const Icon(Icons.favorite_outline_rounded),
          ),
          selectedIcon: const Icon(Icons.favorite_rounded, color: ArcadeColors.magenta),
          label: 'Favorites',
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: hasUpdate,
            child: const Icon(Icons.person_outline_rounded),
          ),
          selectedIcon: const Icon(Icons.person_rounded, color: ArcadeColors.cyan),
          label: 'Profile',
        ),
      ],
    );
  }
}

class _CybusSideRail extends StatelessWidget {
  const _CybusSideRail({
    required this.activeTab,
    required this.favoritesCount,
    required this.hasUpdate,
    required this.onSelect,
  });

  final CybusTab activeTab;
  final int favoritesCount;
  final bool hasUpdate;
  final ValueChanged<CybusTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: activeTab.index,
      backgroundColor: ArcadeColors.bgSurface.withValues(alpha: 0.85),
      indicatorColor: ArcadeColors.cyan.withValues(alpha: 0.22),
      labelType: NavigationRailLabelType.all,
      leading: const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: CybusLogo(size: 38, showWordmark: false),
      ),
      onDestinationSelected: (i) => onSelect(CybusTab.values[i]),
      destinations: <NavigationRailDestination>[
        const NavigationRailDestination(
          icon: Icon(Icons.explore_outlined),
          selectedIcon: Icon(Icons.explore_rounded, color: ArcadeColors.cyan),
          label: Text('Discover'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded, color: ArcadeColors.cyan),
          label: Text('Library'),
        ),
        NavigationRailDestination(
          icon: Badge(
            isLabelVisible: favoritesCount > 0,
            label: Text('$favoritesCount'),
            child: const Icon(Icons.favorite_outline_rounded),
          ),
          selectedIcon:
              const Icon(Icons.favorite_rounded, color: ArcadeColors.magenta),
          label: const Text('Favorites'),
        ),
        NavigationRailDestination(
          icon: Badge(
            isLabelVisible: hasUpdate,
            child: const Icon(Icons.person_outline_rounded),
          ),
          selectedIcon: const Icon(Icons.person_rounded, color: ArcadeColors.cyan),
          label: const Text('Profile'),
        ),
      ],
    );
  }
}

class SliverCenterMaxWidthGrid extends StatelessWidget {
  const SliverCenterMaxWidthGrid({
    super.key,
    required this.crossAxisCount,
    required this.games,
    required this.cache,
    required this.onTapGame,
  });

  final int crossAxisCount;
  final List<GameMeta> games;
  final AppCacheController cache;
  final ValueChanged<GameId> onTapGame;

  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) {
      return SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text(
              'No games matched your filter.',
              style: const TextStyle(color: ArcadeColors.textSecondary),
            ),
          ),
        ),
      );
    }

    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: crossAxisCount >= 4
            ? 1.08
            : (crossAxisCount == 3 ? 1.0 : 0.94),
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final meta = games[index];
          final snap = cache.snapshotFor(meta.id);
          final hasResume = snap != null && !snap.isFinished && snap.moveCount > 0;
          return _GameGridCard(
            meta: meta,
            stats: cache.statsFor(meta.id),
            isFavorite: cache.isFavorite(meta.id),
            hasResume: hasResume,
            onToggleFavorite: () => cache.toggleFavorite(meta.id),
            onTap: () => onTapGame(meta.id),
          );
        },
        childCount: games.length,
      ),
    );
  }
}

class _HorizontalGameStrip extends StatelessWidget {
  const _HorizontalGameStrip({
    required this.ids,
    required this.cache,
    required this.onTapGame,
  });

  final List<GameId> ids;
  final AppCacheController cache;
  final ValueChanged<GameId> onTapGame;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 126,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: ids.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final meta = GameCatalog.byId(ids[index]);
          final theme = GameThemes.of(meta.id);
          return SizedBox(
            width: 158,
            child: _HoverableTapWrapper(
              onTap: () => onTapGame(meta.id),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: theme.cardGradient,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.36),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        GameArtwork(gameId: meta.id, size: 38),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => cache.toggleFavorite(meta.id),
                          child: Icon(
                            cache.isFavorite(meta.id)
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 18,
                            color: cache.isFavorite(meta.id)
                                ? ArcadeColors.magenta
                                : ArcadeColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ArcadeColors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          meta.category.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.primary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GameGridCard extends StatelessWidget {
  const _GameGridCard({
    required this.meta,
    required this.stats,
    required this.isFavorite,
    required this.hasResume,
    required this.onToggleFavorite,
    required this.onTap,
  });

  final GameMeta meta;
  final GameStats stats;
  final bool isFavorite;
  final bool hasResume;
  final VoidCallback onToggleFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = GameThemes.of(meta.id);
    return _HoverableTapWrapper(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          gradient: theme.cardGradient,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: theme.primary.withValues(alpha: 0.34),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: theme.primary.withValues(alpha: 0.1),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                GameArtwork(gameId: meta.id, size: 44),
                const Spacer(),
                if (hasResume)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: ArcadeColors.amber.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'SAVED',
                      style: TextStyle(
                        color: ArcadeColors.amber,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                GestureDetector(
                  onTap: onToggleFavorite,
                  child: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 19,
                    color: isFavorite
                        ? ArcadeColors.magenta
                        : ArcadeColors.textMuted,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              meta.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ArcadeColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              meta.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ArcadeColors.textSecondary,
                fontSize: 11.5,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    meta.category.label,
                    style: TextStyle(
                      color: theme.primary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  stats.plays > 0
                      ? '${stats.wins}W'
                      : (meta.supportsBot ? 'AI' : '${meta.maxPlayers}P'),
                  style: const TextStyle(
                    color: ArcadeColors.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinuePlayingCard extends StatelessWidget {
  const _ContinuePlayingCard({
    required this.meta,
    required this.snapshot,
    required this.stats,
    required this.enableBlur,
    required this.onResume,
  });

  final GameMeta meta;
  final CachedGameState? snapshot;
  final GameStats stats;
  final bool enableBlur;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final theme = GameThemes.of(meta.id);
    final hasUnfinished =
        snapshot != null && !snapshot!.isFinished && snapshot!.moveCount > 0;
    final sub = hasUnfinished
        ? 'Move ${snapshot!.moveCount} · ${formatRelativeTime(snapshot!.updatedAt)}'
        : (stats.plays > 0
            ? 'Wins ${stats.wins} · Best ${stats.highScore}'
            : meta.subtitle);

    return CybusGlassCard(
      accentColor: theme.primary,
      secondaryColor: theme.secondary,
      enableBlur: enableBlur,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: <Widget>[
          GameArtwork(gameId: meta.id, size: 52),
          const SizedBox(width: 14),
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
                const SizedBox(height: 2),
                Text(
                  sub,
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
          const SizedBox(width: 10),
          ArcadeButton(
            label: hasUnfinished ? 'RESUME' : 'PLAY',
            icon: Icons.play_arrow_rounded,
            color: theme.primary,
            compact: true,
            onPressed: onResume,
          ),
        ],
      ),
    );
  }
}

class _UpdateBannerCard extends StatelessWidget {
  const _UpdateBannerCard({
    required this.updater,
    required this.onOpenCenter,
  });

  final AppUpdateController updater;
  final VoidCallback onOpenCenter;

  @override
  Widget build(BuildContext context) {
    final update = updater.availableUpdate;
    if (update == null) return const SizedBox.shrink();
    final critical = updater.isCriticalUpdate;
    final accent = critical ? ArcadeColors.coral : ArcadeColors.emerald;

    return CybusGlassCard(
      accentColor: accent,
      enableBlur: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                critical
                    ? Icons.system_security_update_warning_rounded
                    : Icons.system_update_rounded,
                color: accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      critical
                          ? 'Required Update v${update.versionName}'
                          : 'CYBUS v${update.versionName} Available',
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (update.releaseNotes.isNotEmpty)
                      Text(
                        update.releaseNotes.first,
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
              if (!critical && updater.state == UpdateState.available)
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: ArcadeColors.textMuted),
                  onPressed: updater.dismissOptionalUpdate,
                ),
            ],
          ),
          if (updater.state == UpdateState.downloading) ...<Widget>[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: updater.totalBytes != null ? updater.downloadProgress : null,
              color: accent,
              backgroundColor: ArcadeColors.bgElevated,
            ),
          ] else ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                ArcadeButton(
                  label: updater.state == UpdateState.readyToInstall
                      ? 'INSTALL UPDATE'
                      : 'UPDATE NOW',
                  icon: Icons.download_rounded,
                  color: accent,
                  compact: true,
                  onPressed: updater.state == UpdateState.readyToInstall
                      ? updater.triggerAndroidInstall
                      : updater.startUpdate,
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onOpenCenter,
                  child: const Text('Release Notes'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _UpdateCenterCard extends StatelessWidget {
  const _UpdateCenterCard({
    required this.updater,
    required this.lastCheckIso,
    required this.onEditFeedUrl,
  });

  final AppUpdateController updater;
  final String? lastCheckIso;
  final VoidCallback onEditFeedUrl;

  @override
  Widget build(BuildContext context) {
    final update = updater.availableUpdate;
    final parsedLast =
        lastCheckIso != null ? DateTime.tryParse(lastCheckIso!) : null;
    final lastText = parsedLast != null
        ? 'Last checked ${formatRelativeTime(parsedLast)}'
        : 'Offline ready · Tap to check for new builds';

    return CybusGlassCard(
      accentColor: ArcadeColors.cyan,
      enableBlur: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const CybusLogo(size: 36, showWordmark: false),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'CYBUS v${updater.currentVersion} (Build ${updater.currentBuild})',
                      style: const TextStyle(
                        color: ArcadeColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      lastText,
                      style: const TextStyle(
                        color: ArcadeColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Configure Release Feed',
                onPressed: onEditFeedUrl,
                icon: const Icon(Icons.link_rounded,
                    color: ArcadeColors.textSecondary),
              ),
            ],
          ),
          if (updater.errorMessage != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ArcadeColors.coral.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: ArcadeColors.coral.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                updater.errorMessage!,
                style: const TextStyle(
                  color: ArcadeColors.coral,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (updater.state == UpdateState.upToDate) ...<Widget>[
            const SizedBox(height: 10),
            const Text(
              'You are running the latest CYBUS release.',
              style: TextStyle(
                color: ArcadeColors.emerald,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (update != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              'New Version v${update.versionName} ${updater.isCriticalUpdate ? "(Critical Security Update)" : "(Optional)"}',
              style: TextStyle(
                color: updater.isCriticalUpdate
                    ? ArcadeColors.coral
                    : ArcadeColors.emerald,
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            ...update.releaseNotes.map(
              (n) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '• $n',
                  style: const TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
          if (updater.state == UpdateState.downloading) ...<Widget>[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: updater.totalBytes != null ? updater.downloadProgress : null,
              color: ArcadeColors.cyan,
              backgroundColor: ArcadeColors.bgElevated,
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Text(
                  '${(updater.downloadProgress * 100).round()}% downloaded',
                  style: const TextStyle(
                    color: ArcadeColors.cyan,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: updater.cancelDownload,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
          if (updater.state == UpdateState.permissionNeeded) ...<Widget>[
            const SizedBox(height: 10),
            const Text(
              'Android requires "Install unknown apps" permission for CYBUS to complete installation.',
              style: TextStyle(color: ArcadeColors.amber, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                ArcadeButton(
                  label: 'OPEN SETTINGS',
                  icon: Icons.security_rounded,
                  color: ArcadeColors.amber,
                  compact: true,
                  onPressed: updater.openInstallPermissionSettings,
                ),
                const SizedBox(width: 8),
                ArcadeButton(
                  label: 'RETRY INSTALL',
                  icon: Icons.install_mobile_rounded,
                  color: ArcadeColors.emerald,
                  compact: true,
                  onPressed: updater.triggerAndroidInstall,
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: <Widget>[
              ArcadeButton(
                label: updater.state == UpdateState.checking
                    ? 'CHECKING...'
                    : 'CHECK FOR UPDATES',
                icon: Icons.refresh_rounded,
                color: ArcadeColors.cyan,
                outlined: true,
                compact: true,
                onPressed: updater.state == UpdateState.checking
                    ? null
                    : () => updater.checkForUpdates(silent: false),
              ),
              if (update != null &&
                  updater.state != UpdateState.downloading &&
                  updater.state != UpdateState.permissionNeeded)
                ArcadeButton(
                  label: updater.state == UpdateState.readyToInstall
                      ? 'INSTALL v${update.versionName}'
                      : 'DOWNLOAD v${update.versionName}',
                  icon: Icons.download_rounded,
                  color: ArcadeColors.emerald,
                  compact: true,
                  onPressed: updater.state == UpdateState.readyToInstall
                      ? updater.triggerAndroidInstall
                      : updater.startUpdate,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({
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
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            color: ArcadeColors.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
      ],
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.22)
              : ArcadeColors.bgSurface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : ArcadeColors.borderSubtle,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? color : ArcadeColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _HoverableTapWrapper extends StatefulWidget {
  const _HoverableTapWrapper({
    required this.child,
    required this.onTap,
  });

  final Widget child;
  final VoidCallback onTap;

  @override
  State<_HoverableTapWrapper> createState() => _HoverableTapWrapperState();
}

class _HoverableTapWrapperState extends State<_HoverableTapWrapper> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = _pressed ? 0.97 : (_hovered ? 1.02 : 1.0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}
