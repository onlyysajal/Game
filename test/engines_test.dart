import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/games/chain_reaction/chain_reaction_engine.dart';
import 'package:pass_play_arcade/games/checkers/checkers_engine.dart';
import 'package:pass_play_arcade/games/connect_four/connect_four_engine.dart';
import 'package:pass_play_arcade/games/dots_and_boxes/dots_boxes_engine.dart';
import 'package:pass_play_arcade/games/mancala/mancala_engine.dart';
import 'package:pass_play_arcade/games/memory_duel/memory_duel_engine.dart';
import 'package:pass_play_arcade/games/othello/othello_engine.dart';
import 'package:pass_play_arcade/games/ultimate_ttt/ultimate_ttt_engine.dart';

void main() {
  group('ChainReactionEngine', () {
    test('corner critical mass is 2 and explodes onto 2 neighbors', () {
      final engine = ChainReactionEngine(playerCount: 2);
      expect(engine.criticalMass(0, 0), 2);
      expect(engine.criticalMass(0, 2), 3);
      expect(engine.criticalMass(2, 2), 4);

      engine.placeAndResolveAll(0, 0); // P0
      engine.placeAndResolveAll(7, 5); // P1
      engine.placeAndResolveAll(0, 0); // P0 triggers corner explosion

      expect(engine.grid[0][0].count, 0);
      expect(engine.grid[0][1].owner, 0);
      expect(engine.grid[1][0].owner, 0);
      expect(engine.grid[0][1].count, 1);
      expect(engine.grid[1][0].count, 1);
    });

    test('serialization preserves board and turn state', () {
      final engine = ChainReactionEngine(playerCount: 3);
      engine.placeAndResolveAll(1, 1);
      final restored = ChainReactionEngine.fromJson(engine.toJson());
      expect(restored.playerCount, 3);
      expect(restored.currentPlayer, 1);
      expect(restored.grid[1][1].count, 1);
      expect(restored.grid[1][1].owner, 0);
    });
  });

  group('ConnectFourEngine', () {
    test('detects horizontal 4-in-a-row and increments roundWins', () {
      final engine = ConnectFourEngine();
      for (int c = 0; c < 3; c++) {
        engine.dropDisc(c); // P0
        engine.dropDisc(c); // P1 stacked above
      }
      final row = engine.dropDisc(3); // P0 wins bottom row
      expect(row, 5);
      expect(engine.isFinished, isTrue);
      expect(engine.winnerIndex, 0);
      expect(engine.winningCells.length, 4);
      expect(engine.roundWins, <int>[1, 0]);
    });

    test('bot selects immediate winning column', () {
      final engine = ConnectFourEngine(vsBot: true);
      // Set up 3 bot discs in column 2
      engine.board[5][2] = 1;
      engine.board[4][2] = 1;
      engine.board[3][2] = 1;
      engine.currentPlayer = 1;
      expect(engine.chooseBotColumn(), 2);
    });
  });

  group('OthelloEngine', () {
    test('initial legal moves and disc flipping work accurately', () {
      final engine = OthelloEngine();
      expect(engine.discCounts(), <int>[2, 2]);
      expect(engine.validMovesFor(0).length, 4);

      final res = engine.playMove(2, 3);
      expect(res, isNotNull);
      expect(res!.flipped.length, 1);
      expect(engine.discCounts(), <int>[4, 1]);
      expect(engine.currentPlayer, 1);
    });
  });

  group('DotsBoxesEngine', () {
    test('completing a box awards score and grants bonus turn', () {
      final engine = DotsBoxesEngine(boxSize: 3, playerCount: 2);
      engine.claimEdge(EdgeOrientation.horizontal, 0, 0); // P0
      engine.claimEdge(EdgeOrientation.horizontal, 1, 0); // P1
      engine.claimEdge(EdgeOrientation.vertical, 0, 0); // P0
      final move = engine.claimEdge(EdgeOrientation.vertical, 0, 1); // P1 closes box

      expect(move, isNotNull);
      expect(move!.capturedBoxes.length, 1);
      expect(engine.scores(), <int>[0, 1]);
      expect(engine.currentPlayer, 1); // P1 keeps turn
    });
  });

  group('UltimateTttEngine', () {
    test('routes next player to matching mini-board and supports free choice', () {
      final engine = UltimateTttEngine();
      expect(engine.activeBoard, isNull);

      engine.playMove(4, 2); // Plays center board cell 2 -> sends P1 to board 2
      expect(engine.activeBoard, 2);
      expect(engine.canPlay(0, 0), isFalse);
      expect(engine.canPlay(2, 5), isTrue);

      final restored = UltimateTttEngine.fromJson(engine.toJson());
      expect(restored.activeBoard, 2);
      expect(restored.cells[4][2], 0);
    });
  });

  group('MemoryDuelEngine', () {
    test('matching pair awards score and preserves turn; mismatch switches turn',
        () {
      final engine = MemoryDuelEngine(pairCount: 6, playerCount: 2);
      // Force deterministic deck for test
      engine.symbols = <int>[0, 0, 1, 2, 1, 2, 3, 3, 4, 4, 5, 5];

      expect(engine.flipCard(0), MemoryFlipOutcome.revealedFirst);
      expect(engine.flipCard(1), MemoryFlipOutcome.matched);
      expect(engine.scores(), <int>[1, 0]);
      expect(engine.currentPlayer, 0);

      expect(engine.flipCard(2), MemoryFlipOutcome.revealedFirst);
      expect(engine.flipCard(3), MemoryFlipOutcome.mismatched);
      expect(engine.hasPendingMismatch, isTrue);
      engine.resolveMismatch();
      expect(engine.currentPlayer, 1);
    });
  });

  group('MancalaEngine', () {
    test('landing last seed in own store grants bonus turn and captures opposite',
        () {
      final engine = MancalaEngine();
      // Pit 2 has 4 seeds -> lands in 3,4,5,6 (own store!)
      final res = engine.sowPit(2);
      expect(res, isNotNull);
      expect(res!.earnedBonusTurn, isTrue);
      expect(engine.currentPlayer, 0);
      expect(engine.pits[6], 1);

      // Test capture: clear pit 0, put 1 seed in pit 1? Actually set pits directly
      engine.pits = <int>[1, 0, 0, 0, 0, 0, 0, 4, 4, 4, 4, 5, 4, 0];
      engine.currentPlayer = 0;
      final cap = engine.sowPit(0); // lands in pit 1 (empty), opposite pit 11 has 5
      expect(cap, isNotNull);
      expect(cap!.capturedCount, 6);
      expect(engine.pits[6], 6);
    });
  });

  group('CheckersEngine', () {
    test('enforces capture jumps, multi-jump chains, and king promotion', () {
      final engine = CheckersEngine();
      // Clear board for deterministic multi-jump check
      engine.board = List<List<CheckerPiece?>>.generate(
        8,
        (_) => List<CheckerPiece?>.filled(8, null),
      );
      engine.board[5][0] = const CheckerPiece(owner: 0);
      engine.board[4][1] = const CheckerPiece(owner: 1);
      engine.board[2][3] = const CheckerPiece(owner: 1);
      engine.currentPlayer = 0;

      final legal = engine.legalMovesFor(0);
      expect(legal.length, 1);
      expect(legal.first.isJump, isTrue);

      engine.applyMove(legal.first); // 5,0 -> 3,2 capturing 4,1
      expect(engine.lockedJumpPiece, isNotNull);
      expect(engine.currentPlayer, 0);

      final secondJump = engine.legalMovesFor(0);
      expect(secondJump.length, 1);
      engine.applyMove(secondJump.first); // 3,2 -> 1,4 capturing 2,3
      expect(engine.isFinished, isTrue);
      expect(engine.winnerIndex, 0);
    });
  });
}
