import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/app.dart';
import 'package:pass_play_arcade/core/cache/game_cache_service.dart';
import 'package:pass_play_arcade/core/models/game_meta.dart';
import 'package:pass_play_arcade/features/home/game_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('105-Game Catalog Integrity', () {
    test('contains 105 distinct games across 7 categories with unique IDs and titles',
        () {
      expect(GameCatalog.all.length, greaterThanOrEqualTo(100));
      expect(GameCatalog.all.length, 105);
      expect(GameId.values.length, 105);

      final ids = GameCatalog.all.map((m) => m.id).toSet();
      final keys = GameCatalog.all.map((m) => m.id.storageKey).toSet();
      final titles = GameCatalog.all.map((m) => m.title).toSet();
      expect(ids.length, 105);
      expect(keys.length, 105);
      expect(titles.length, 105);

      for (final category in GameCategory.values) {
        expect(GameCatalog.byCategory(category).length, 15,
            reason: '${category.label} should have 15 distinct games');
      }
    });
  });

  group('Home Screen Search, Categories & Launch Flow', () {
    testWidgets('filters by category, searches games, and opens Mode Screen',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final cache = await AppCacheController.load();

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(PassPlayArcadeApp(cache: cache));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('PASS & PLAY'), findsOneWidget);
      expect(find.text('POPULAR GAMES'), findsOneWidget);
      expect(find.text('ALL GAMES (105)'), findsOneWidget);

      // Search for a game in Sports
      await tester.enterText(find.byType(TextField), 'Mini Golf');
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Mini Golf'), findsWidgets);

      // Tap Mini Golf card (last match, after the search TextField) to open GameModeScreen
      await tester.tap(find.text('Mini Golf').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('PASS & PLAY'), findsOneWidget);
      expect(find.text('PLAY WITH BOT'), findsOneWidget);
      expect(find.text('Easy'), findsOneWidget);
      expect(find.text('Hard'), findsOneWidget);
      expect(find.text('Super Hard'), findsOneWidget);

      // Select Super Hard and launch Bot match
      await tester.ensureVisible(find.text('Super Hard'));
      await tester.tap(find.text('Super Hard'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.ensureVisible(find.text('PLAY VS SUPER HARD BOT'));
      await tester.tap(find.text('PLAY VS SUPER HARD BOT'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify In-Game Settings gear exists and opens cleanly
      expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Game Settings'), findsOneWidget);
      expect(find.text('Sound Effects'), findsOneWidget);
      expect(find.text('Background Music'), findsOneWidget);
      expect(find.text('Vibration / Haptics'), findsOneWidget);
    });
  });

  group('All 105 Games Pass & Play + Bot Smoke QA', () {
    testWidgets('all 105 games render cleanly in Pass & Play on phone',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final cache = await AppCacheController.load();

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final meta in GameCatalog.all) {
        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => launchArcadeGame(
                      ctx,
                      gameId: meta.id,
                      cache: cache,
                    ),
                    child: const Text('GO'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('GO'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        await tester.ensureVisible(find.text('START PASS & PLAY'));
        await tester.tap(find.text('START PASS & PLAY'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 280));

        expect(
          find.byIcon(Icons.settings_rounded),
          findsOneWidget,
          reason: '${meta.title} should render GameShell settings gear in Pass & Play',
        );

        navKey.currentState!.popUntil((r) => r.isFirst);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    testWidgets('all 105 games render cleanly vs Bot across difficulties on tablet',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final cache = await AppCacheController.load();

      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const diffs = BotDifficulty.values;
      for (int i = 0; i < GameCatalog.all.length; i++) {
        final meta = GameCatalog.all[i];
        final diff = diffs[i % diffs.length];
        final navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => launchArcadeGame(
                      ctx,
                      gameId: meta.id,
                      cache: cache,
                    ),
                    child: const Text('GO'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('GO'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        await tester.ensureVisible(find.text(diff.label));
        await tester.tap(find.text(diff.label));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.ensureVisible(
          find.text('PLAY VS ${diff.label.toUpperCase()} BOT'),
        );
        await tester.tap(find.text('PLAY VS ${diff.label.toUpperCase()} BOT'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 280));

        expect(
          find.byIcon(Icons.settings_rounded),
          findsOneWidget,
          reason: '${meta.title} (${diff.label} Bot) should render cleanly on tablet',
        );

        navKey.currentState!.popUntil((r) => r.isFirst);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  });
}
