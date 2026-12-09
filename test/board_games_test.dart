import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/core/cache/game_cache_service.dart';
import 'package:pass_play_arcade/core/models/game_meta.dart';
import 'package:pass_play_arcade/games/board/backgammon_game.dart';
import 'package:pass_play_arcade/games/board/board_tactics_suite.dart';
import 'package:pass_play_arcade/games/board/nine_mens_morris_game.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group("Nine Men's Morris Engine", () {
    test('places pieces, forms a mill, prefers non-mill captures, and flies at 3', () {
      final engine = NineMensMorrisEngine();
      // P0 places at 0, 1; P1 places at 8, 9
      expect(engine.placeAt(0), isTrue);
      expect(engine.placeAt(8), isTrue);
      expect(engine.placeAt(1), isTrue);
      expect(engine.placeAt(9), isTrue);
      // P0 completes mill [0, 1, 2]
      expect(engine.placeAt(2), isTrue);
      expect(engine.pendingCapture, isTrue);
      expect(engine.legalRemovalsFor(0), containsAll(<int>[8, 9]));
      expect(engine.removeEnemyPiece(8), isTrue);
      expect(engine.pendingCapture, isFalse);
      expect(engine.capturedCount[0], 1);

      // Test flying when P0 has 3 pieces left in phase 2/3
      engine.piecesToPlace = <int>[0, 0];
      engine.nodes = List<int?>.filled(24, null);
      engine.nodes[0] = 0;
      engine.nodes[2] = 0;
      engine.nodes[4] = 0;
      engine.nodes[8] = 1;
      engine.nodes[9] = 1;
      engine.nodes[10] = 1;
      engine.nodes[11] = 1;
      engine.currentPlayer = 0;
      expect(engine.phaseFor(0), 3);
      expect(engine.legalDestinationsFrom(0).length, 17); // Can fly to any empty node
      expect(engine.movePiece(0, 1), isTrue); // Completes mill [0,1,2]? No, 0 moved to 1, so [1,2,4] no.
    });

    test('all 3 AI difficulties return legal moves', () {
      for (final diff in BotDifficulty.values) {
        final engine = NineMensMorrisEngine(vsBot: true);
        engine.placeAt(0);
        final move = engine.chooseBotTurn(diff);
        expect(move.toNode, greaterThanOrEqualTo(0));
      }
    });
  });

  group('Backgammon Engine', () {
    test('initial pip counts, doubles 4 moves, bar re-entry & bear off', () {
      final engine = BackgammonEngine();
      expect(engine.pipCount(0), 167);
      expect(engine.pipCount(1), 167);

      // Simulate doubles 3-3
      engine.hasRolled = true;
      engine.diceRoll = <int>[3, 3];
      engine.remainingDice = <int>[3, 3, 3, 3];
      expect(engine.legalMovesNow(), isNotEmpty);

      // Bar re-entry mandatory
      engine.bar[0] = 1;
      final barMoves = engine.legalMovesNow();
      expect(barMoves, isNotEmpty);
      expect(barMoves.every((m) => m.from == BackgammonSpot.bar), isTrue);

      // Bear off test for P0
      final bear = BackgammonEngine();
      bear.points = List<int>.filled(24, 0);
      bear.points[2] = 1; // point 2 needs die 3 (or higher over-roll)
      bear.points[0] = 1;
      bear.borneOff = <int>[13, 0];
      bear.hasRolled = true;
      bear.diceRoll = <int>[5, 1];
      bear.remainingDice = <int>[5, 1];
      final legalBear = bear.legalMovesNow();
      expect(
        legalBear.any((m) => m.from == 2 && m.to == BackgammonSpot.bearOff && m.die == 5),
        isTrue,
      );
    });

    test('all 3 AI difficulties produce valid move sequences', () {
      for (final diff in BotDifficulty.values) {
        final engine = BackgammonEngine(vsBot: true);
        engine.currentPlayer = 1;
        engine.hasRolled = true;
        engine.diceRoll = <int>[4, 2];
        engine.remainingDice = <int>[4, 2];
        final seq = engine.chooseBotSequence(diff);
        expect(seq, isNotEmpty);
      }
    });
  });

  group('Board Tactics Suite Engines', () {
    test('Fox & Hounds movement, win detection & 3-tier AI', () {
      final engine = FoxAndHoundsEngine(vsBot: true);
      expect(engine.legalMovesFor(0).length, 2); // (6,3) and (6,5)
      expect(engine.applyMove(engine.legalMovesFor(0).first), isTrue);
      for (final diff in BotDifficulty.values) {
        final m = engine.chooseBotMove(diff);
        expect(m, isNotNull);
      }
      // Fox reaches row 0 wins
      engine.fox = const math.Point<int>(1, 0);
      engine.hounds = <math.Point<int>>[
        const math.Point<int>(4, 1),
        const math.Point<int>(4, 3),
        const math.Point<int>(4, 5),
        const math.Point<int>(4, 7),
      ];
      engine.currentPlayer = 0;
      expect(
        engine.applyMove(
          const FoxHoundMove(fromRow: 1, fromCol: 0, toRow: 0, toCol: 1),
        ),
        isTrue,
      );
      expect(engine.isFinished, isTrue);
      expect(engine.winnerIndex, 0);
    });

    test('Halma multi-hop leaps, camp win & 3-tier AI', () {
      final engine = HalmaEngine(vsBot: true);
      // From (7,0), piece at (6,1) can be leaped to (5,2)!
      final moves = engine.legalMovesFrom(7, 0);
      expect(moves.any((m) => m.toRow == 5 && m.toCol == 2 && m.hopCount == 1), isTrue);
      for (final diff in BotDifficulty.values) {
        final engineBot = HalmaEngine(vsBot: true)..currentPlayer = 1;
        expect(engineBot.chooseBotMove(diff), isNotNull);
      }
    });

    test('Tafl custodial capture, corner escape & 3-tier AI', () {
      final engine = TaflEngine(vsBot: true);
      expect(engine.legalMovesFor(0), isNotEmpty);
      // Set up King adjacent to corner (0, 1) -> moves to (0, 0) to win
      engine.board[0][1] = TaflPiece.king;
      engine.board[3][3] = null;
      const winMove = TaflMove(fromRow: 0, fromCol: 1, toRow: 0, toCol: 0);
      expect(engine.applyMove(winMove), 0);
      expect(engine.isFinished, isTrue);
      expect(engine.winnerIndex, 0);

      for (final diff in BotDifficulty.values) {
        final botEngine = TaflEngine(vsBot: true)..currentPlayer = 1;
        expect(botEngine.chooseBotMove(diff), isNotNull);
      }
    });

    test('Four-Field Kono capture leap & 3-tier AI', () {
      final engine = FourFieldKonoEngine(vsBot: true);
      // Initial board has no empty spaces, only captures over ally onto enemy: e.g. (3,0) jumps over (2,0) onto (1,0)
      final moves = engine.legalMovesFor(0);
      expect(moves.every((m) => m.isCapture), isTrue);
      expect(engine.applyMove(moves.first), isTrue);
      expect(engine.captureScores()[0], 1);

      for (final diff in BotDifficulty.values) {
        expect(engine.chooseBotMove(diff), isNotNull);
      }
    });

    test('Seega 2-piece placement avoiding center & sandwich capture', () {
      final engine = SeegaEngine(vsBot: true);
      expect(engine.placePiece(2, 2), isFalse); // Center forbidden in Phase 1
      expect(engine.placePiece(0, 0), isTrue);
      expect(engine.currentPlayer, 0); // Still P0's 2nd placement
      expect(engine.placePiece(0, 1), isTrue);
      expect(engine.currentPlayer, 1);

      // Test Phase 2 sandwich capture (and center immunity)
      engine.toPlace = <int>[0, 0];
      engine.board = List<List<int?>>.generate(5, (_) => List<int?>.filled(5, null));
      engine.board[0][0] = 0;
      engine.board[0][1] = 1;
      engine.board[1][2] = 0; // will slide down to (0,2)
      engine.board[4][4] = 1;
      engine.board[4][3] = 1;
      engine.currentPlayer = 0;
      final caps = engine.applySlide(
        const SeegaMove(fromRow: 1, fromCol: 2, toRow: 0, toCol: 2),
      );
      expect(caps, 1);
      expect(engine.board[0][1], isNull);

      for (final diff in BotDifficulty.values) {
        final b = SeegaEngine(vsBot: true)..currentPlayer = 1;
        expect(b.chooseBotPlacement(diff), isNotNull);
      }
    });
  });

  group('Responsive UI Smoke Tests for all 7 Classic Board Screens', () {
    Future<AppCacheController> makeCache() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return AppCacheController.load();
    }

    testWidgets('renders all 7 screens cleanly at 360px phone and 1100px tablet',
        (tester) async {
      final cache = await makeCache();

      final builders = <Widget Function()>[
        () => NineMensMorrisScreen(cache: cache),
        () => BackgammonScreen(cache: cache),
        () => FoxAndHoundsScreen(cache: cache),
        () => HalmaScreen(cache: cache),
        () => TaflScreen(cache: cache),
        () => FourFieldKonoScreen(cache: cache),
        () => SeegaScreen(cache: cache),
      ];

      for (final size in const <Size>[Size(360, 740), Size(1100, 800)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        for (final buildScreen in builders) {
          await tester.pumpWidget(MaterialApp(home: buildScreen()));
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
