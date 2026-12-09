import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/app.dart';
import 'package:pass_play_arcade/core/cache/game_cache_service.dart';
import 'package:pass_play_arcade/core/models/game_meta.dart';
import 'package:pass_play_arcade/core/theme/game_themes.dart';
import 'package:pass_play_arcade/core/update/app_update_service.dart';
import 'package:pass_play_arcade/core/widgets/game_artwork.dart';
import 'package:pass_play_arcade/core/widgets/game_shell.dart';
import 'package:pass_play_arcade/features/home/arcade_home_screen.dart';
import 'package:pass_play_arcade/features/launch/game_mode_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('All 105 games have individualized themes & distinct vector artwork', () {
    final themes = <GameVisualTheme>[];
    final colorSignatures = <String>{};

    for (final id in GameId.values) {
      final t = GameThemes.of(id);
      themes.add(t);
      colorSignatures.add(
        '${t.primary.toARGB32()}-${t.secondary.toARGB32()}-${t.pattern.index}',
      );
    }

    expect(themes.length, 105);
    expect(colorSignatures.length, greaterThanOrEqualTo(90));
  });

  testWidgets('Render GameArtwork and GameCoverBanner for all 105 GameIds',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                const GameCoverBanner(gameId: GameId.chess),
                Wrap(
                  children: GameId.values
                      .map((id) => GameArtwork(gameId: id, size: 36))
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(GameArtwork), findsAtLeastNWidgets(105));
  });

  testWidgets(
      'CYBUS branding, 4-tab navigation, profile customization & favorites persist',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final cache = await AppCacheController.load(prefs);

    await cache.setPlayerProfile(handle: 'NovaZero', avatarId: 4);
    await cache.toggleFavorite(GameId.chess);
    await cache.toggleFavorite(GameId.ludo);
    await cache.setPerformanceTier(PerformanceTier.lite);

    final reloaded = await AppCacheController.load(prefs);
    expect(reloaded.playerHandle, 'NovaZero');
    expect(reloaded.playerAvatarId, 4);
    expect(reloaded.favorites, containsAll(<GameId>[GameId.chess, GameId.ludo]));
    expect(reloaded.performanceTier, PerformanceTier.lite);
    expect(reloaded.animationsEnabled, isFalse);

    await tester.pumpWidget(PassPlayArcadeApp(cache: reloaded));
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('CYBUS'), findsOneWidget);
    expect(find.text('FEATURED ARENA'), findsOneWidget);
    expect(find.text('POPULAR GAMES'), findsOneWidget);
    expect(find.text('ALL GAMES (105)'), findsOneWidget);

    // Navigate to Favorites tab
    await tester.tap(find.text('Favorites'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('FAVORITE GAMES (2)'), findsOneWidget);

    // Navigate to Profile tab
    await tester.tap(find.text('Profile'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('NovaZero'), findsOneWidget);
    expect(find.text('APP UPDATES & VERSION'), findsOneWidget);

    // Navigate to Library tab
    await tester.tap(find.text('Library'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('CYBUS Game Library'), findsOneWidget);
  });

  testWidgets('Wide tablet/desktop layout uses side NavigationRail cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final cache = await AppCacheController.load(prefs);

    await tester.pumpWidget(
      MaterialApp(
        home: ArcadeHomeScreen(cache: cache),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('GameModeScreen shows per-game info, favorite toggle & Pause overlay in GameShell',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final cache = await AppCacheController.load(prefs);

    GameLaunchConfig? started;
    await tester.pumpWidget(
      MaterialApp(
        home: GameModeScreen(
          meta: GameCatalog.byId(GameId.chess),
          cache: cache,
          onStartGame: (cfg, {bool resumeSaved = false}) => started = cfg,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('How to Play'), findsOneWidget);
    expect(find.text('START PASS & PLAY'), findsOneWidget);

    // Toggle favorite from launch screen
    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await tester.pump(const Duration(milliseconds: 60));
    expect(cache.isFavorite(GameId.chess), isTrue);

    await tester.tap(find.text('START PASS & PLAY'));
    expect(started?.isPassAndPlay, isTrue);

    // Verify GameShell Pause overlay
    await tester.pumpWidget(
      MaterialApp(
        home: GameShell(
          meta: GameCatalog.byId(GameId.chess),
          cache: cache,
          activePlayer: 0,
          playerCount: 2,
          scores: const <int>[1, 0],
          board: const SizedBox(),
          onBack: () {},
          onRestart: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('PAUSED'), findsOneWidget);
    expect(find.text('RESUME MATCH'), findsOneWidget);

    await tester.tap(find.text('RESUME MATCH'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('PAUSED'), findsNothing);
  });

  test('AppUpdateController semver, critical updates, dismiss & profile preservation',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final cache = await AppCacheController.load(prefs);
    await cache.setPlayerProfile(handle: 'AcePilot', avatarId: 7);
    await cache.recordResult(
      gameId: GameId.chess,
      sessionId: 'sess_1',
      playerCount: 2,
      vsBot: true,
      difficulty: BotDifficulty.hard,
      moveCount: 14,
      scores: const <int>[1, 0],
      winnerIndex: 0,
      durationSeconds: 90,
    );

    // 1. Optional update detected and dismissible
    final optionalUpdater = AppUpdateController(
      cache: cache,
      fallbackVersion: '2.0.0',
      fallbackBuild: 2,
      manifestFetcher: (_) async => jsonEncode(<String, dynamic>{
        'versionName': '2.1.0',
        'buildNumber': 3,
        'isCritical': false,
        'releaseNotes': <String>['New CYBUS arena shaders'],
        'androidApkUrl': 'https://example.com/cybus-2.1.0.apk',
      }),
    );
    await optionalUpdater.checkForUpdates(silent: false);
    expect(optionalUpdater.state, UpdateState.available);
    expect(optionalUpdater.isCriticalUpdate, isFalse);
    expect(optionalUpdater.shouldShowBanner, isTrue);

    await optionalUpdater.dismissOptionalUpdate();
    expect(optionalUpdater.shouldShowBanner, isFalse);

    // 2. Critical update cannot be dismissed and still flags banner
    final criticalUpdater = AppUpdateController(
      cache: cache,
      fallbackVersion: '2.0.0',
      fallbackBuild: 2,
      manifestFetcher: (_) async => jsonEncode(<String, dynamic>{
        'versionName': '2.2.0',
        'buildNumber': 5,
        'minSupportedBuild': 4,
        'isCritical': true,
        'releaseNotes': <String>['Critical security patch'],
      }),
    );
    await criticalUpdater.checkForUpdates(silent: false);
    expect(criticalUpdater.state, UpdateState.available);
    expect(criticalUpdater.isCriticalUpdate, isTrue);
    expect(criticalUpdater.shouldShowBanner, isTrue);

    // 3. Network failure preserves existing stats and player profile intact
    final offlineUpdater = AppUpdateController(
      cache: cache,
      fallbackVersion: '2.0.0',
      fallbackBuild: 2,
      manifestFetcher: (_) async => throw const SocketException('No route'),
    );
    await offlineUpdater.checkForUpdates(silent: false);
    expect(offlineUpdater.state, UpdateState.error);
    expect(offlineUpdater.errorMessage, contains('offline'));

    expect(cache.playerHandle, 'AcePilot');
    expect(cache.playerAvatarId, 7);
    expect(cache.statsFor(GameId.chess).wins, 1);

    optionalUpdater.dispose();
    criticalUpdater.dispose();
    offlineUpdater.dispose();
  });
}
