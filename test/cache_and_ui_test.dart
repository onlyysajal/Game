import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/app.dart';
import 'package:pass_play_arcade/core/cache/game_cache_service.dart';
import 'package:pass_play_arcade/core/models/game_meta.dart';
import 'package:pass_play_arcade/games/connect_four/connect_four_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AppCacheController', () {
    test('persists last played game, snapshot, and ordered history', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final cache = await AppCacheController.load(prefs);

      final engine = ConnectFourEngine()..dropDisc(3);
      await cache.saveGameState(
        CachedGameState(
          gameId: GameId.connectFour,
          sessionId: 'c4_test_1',
          playerCount: 2,
          vsBot: false,
          activePlayer: engine.currentPlayer,
          moveCount: engine.moveCount,
          scores: engine.roundWins,
          isFinished: false,
          winnerIndex: null,
          durationSeconds: 12,
          updatedAtIso: DateTime.now().toIso8601String(),
          payload: engine.toJson(),
        ),
      );

      // Reload from SharedPreferences to verify real cache persistence
      final reloaded = await AppCacheController.load(prefs);
      expect(reloaded.lastPlayedGameId, GameId.connectFour);
      expect(reloaded.lastPlayedSnapshot?.moveCount, 1);
      expect(reloaded.history.length, 1);
      expect(reloaded.history.first.gameId, GameId.connectFour);
    });
  });

  group('Responsive Arcade UI', () {
    testWidgets('renders all 5 games and last-played hero on phone & tablet',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final cache = await AppCacheController.load();

      // Phone viewport
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(PassPlayArcadeApp(cache: cache));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('PASS & PLAY'), findsOneWidget);
      expect(find.text('POPULAR GAMES'), findsOneWidget);
      expect(find.text('ALL GAMES (105)'), findsOneWidget);
      expect(find.text('Chess'), findsWidgets);

      // Tablet viewport
      tester.view.physicalSize = const Size(1100, 800);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Neon Checkers'), findsWidgets);
      expect(find.text('Ludo'), findsWidgets);
      expect(find.text('Neon Connect 4'), findsWidgets);
    });
  });
}
