import 'package:flutter/material.dart';
import '../../core/cache/game_cache_service.dart';
import '../../core/models/game_meta.dart';
import '../../games/arcade/arcade_action_suite.dart';
import '../../games/arcade/arcade_canvas_suite.dart';
import '../../games/board/backgammon_game.dart';
import '../../games/board/board_tactics_suite.dart';
import '../../games/board/chess_game.dart';
import '../../games/board/ludo_game.dart';
import '../../games/board/nine_mens_morris_game.dart';
import '../../games/board/snakes_ladders_game.dart';
import '../../games/board/tic_tac_toe_game.dart';
import '../../games/cards/classic_cards_suite.dart';
import '../../games/cards/shedding_cards_suite.dart';
import '../../games/cards/solitaire_game.dart';
import '../../games/cards/trick_cards_suite.dart';
import '../../games/chain_reaction/chain_reaction_screen.dart';
import '../../games/checkers/checkers_screen.dart';
import '../../games/connect_four/connect_four_screen.dart';
import '../../games/dots_and_boxes/dots_boxes_screen.dart';
import '../../games/mancala/mancala_screen.dart';
import '../../games/memory_duel/memory_duel_screen.dart';
import '../../games/othello/othello_screen.dart';
import '../../games/party/party_acting_draw_word.dart';
import '../../games/party/party_quiz_wheel.dart';
import '../../games/party/party_reflex_math.dart';
import '../../games/puzzle/grid_puzzles_suite.dart';
import '../../games/puzzle/word_logic_puzzles_suite.dart';
import '../../games/sports/sports_arena_suite.dart';
import '../../games/sports/sports_match_suite.dart';
import '../../games/sports/sports_precision_suite.dart';
import '../../games/strategy/strategy_board_suite.dart';
import '../../games/ultimate_ttt/ultimate_ttt_screen.dart';
import '../launch/game_mode_screen.dart';

/// Launches a game via the Game Mode Selection Screen (or directly on quick resume).
Future<void> launchArcadeGame(
  BuildContext context, {
  required GameId gameId,
  required AppCacheController cache,
  bool forceFresh = false,
  bool skipModeScreenOnResume = false,
}) async {
  if (forceFresh) {
    await cache.clearSnapshot(gameId);
  }
  final snapshot = forceFresh ? null : cache.snapshotFor(gameId);

  if (!context.mounted) return;

  if (skipModeScreenOnResume && snapshot != null && !snapshot.isFinished) {
    await Navigator.of(context).push<void>(
      _arcadeRoute(
        (ctx) => _buildGameScreen(
          ctx,
          gameId: gameId,
          cache: cache,
          initialSnapshot: snapshot,
        ),
      ),
    );
    return;
  }

  await Navigator.of(context).push<void>(
    _arcadeRoute(
      (modeCtx) => GameModeScreen(
        meta: GameCatalog.byId(gameId),
        cache: cache,
        onStartGame: (config, {bool resumeSaved = false}) {
          Navigator.of(modeCtx).pushReplacement(
            _arcadeRoute(
              (gameCtx) => _buildGameScreen(
                gameCtx,
                gameId: gameId,
                cache: cache,
                initialSnapshot: resumeSaved ? snapshot : null,
                launchConfig: resumeSaved ? null : config,
              ),
            ),
          );
        },
      ),
    ),
  );
}

PageRouteBuilder<void> _arcadeRoute(WidgetBuilder builder) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

Widget _buildGameScreen(
  BuildContext gameCtx, {
  required GameId gameId,
  required AppCacheController cache,
  CachedGameState? initialSnapshot,
  GameLaunchConfig? launchConfig,
}) {
  void handleChangeMode() {
    Navigator.of(gameCtx).pushReplacement(
      _arcadeRoute(
        (modeCtx) => GameModeScreen(
          meta: GameCatalog.byId(gameId),
          cache: cache,
          onStartGame: (config, {bool resumeSaved = false}) {
            Navigator.of(modeCtx).pushReplacement(
              _arcadeRoute(
                (nextCtx) => _buildGameScreen(
                  nextCtx,
                  gameId: gameId,
                  cache: cache,
                  initialSnapshot: resumeSaved ? cache.snapshotFor(gameId) : null,
                  launchConfig: resumeSaved ? null : config,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  switch (gameId) {
    // Classic Board (15)
    case GameId.chess:
      return ChessScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.checkers:
      return CheckersScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.ludo:
      return LudoScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.snakesLadders:
      return SnakesLaddersScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.ticTacToe:
      return TicTacToeScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.connectFour:
      return ConnectFourScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.nineMensMorris:
      return NineMensMorrisScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.othello:
      return OthelloScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.mancala:
      return MancalaScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.backgammon:
      return BackgammonScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.foxAndHounds:
      return FoxAndHoundsScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.halma:
      return HalmaScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.tafl:
      return TaflScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.fourFieldKono:
      return FourFieldKonoScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.seega:
      return SeegaScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Card Games (15)
    case GameId.solitaire:
      return SolitaireScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.crazyEights:
      return CrazyEightsScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.hearts:
      return HeartsScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.spades:
      return SpadesScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.warCard:
      return WarCardScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.goFish:
      return GoFishScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.oldMaid:
      return OldMaidScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.memoryDuel:
      return MemoryDuelScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.rummy:
      return RummyScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.blackjack:
      return BlackjackScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.spitDuel:
      return SpitDuelScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.president:
      return PresidentScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.pokerDraw:
      return PokerDrawScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.highLow:
      return HighLowScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.thirtyOne:
      return ThirtyOneScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Puzzle & Brain (15)
    case GameId.sudoku:
      return SudokuScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.game2048:
      return Game2048Screen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.minesweeper:
      return MinesweeperScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.wordSearch:
      return WordSearchScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.hangman:
      return HangmanScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.mastermind:
      return MastermindScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.calcudoku:
      return CalcudokuScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.slidingPuzzle:
      return SlidingPuzzleScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.matchstickPuzzle:
      return MatchstickPuzzleScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.patternMemory:
      return PatternMemoryScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.nonogram:
      return NonogramScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.lightsOut:
      return LightsOutScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.wordGuess5:
      return WordGuess5Screen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.waterSort:
      return WaterSortScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.colorFlood:
      return ColorFloodScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Strategy (15)
    case GameId.dotsAndBoxes:
      return DotsBoxesScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.chainReaction:
      return ChainReactionScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.ultimateTicTacToe:
      return UltimateTttScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.nim:
      return NimScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.battleship:
      return BattleshipScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.hex:
      return HexScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.gomoku:
      return GomokuScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.pathDuel:
      return PathDuelScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.towerOfHanoi:
      return TowerOfHanoiScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.pegSolitaire:
      return PegSolitaireScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.domineering:
      return DomineeringScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.chomp:
      return ChompScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.ataxx:
      return AtaxxScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.breakthrough:
      return BreakthroughScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.isola:
      return IsolaScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Arcade & Reflex (15)
    case GameId.pong:
      return PongScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.breakout:
      return BreakoutScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.snake:
      return SnakeScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.flappy:
      return FlappyScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.brickShooter:
      return BrickShooterScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.reactionTest:
      return ReactionTestScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.whackAMole:
      return WhackAMoleScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.colorSwitch:
      return ColorSwitchScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.endlessRunner:
      return EndlessRunnerScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.avoidObstacles:
      return AvoidObstaclesScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.spaceInvaders:
      return SpaceInvadersScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.asteroidBlaster:
      return AsteroidBlasterScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.stackTower:
      return StackTowerScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.fruitSlice:
      return FruitSliceScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.pacMaze:
      return PacMazeScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Party & Multiplayer (15)
    case GameId.charades:
      return CharadesScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.quickDraw:
      return QuickDrawScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.wordGuess:
      return WordGuessScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.truthOrDare:
      return TruthOrDareScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.fastTap:
      return FastTapScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.memoryChallenge:
      return MemoryChallengeScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.emojiGuess:
      return EmojiGuessScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.numberGuess:
      return NumberGuessScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.rockPaperScissors:
      return RockPaperScissorsScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.quickMath:
      return QuickMathScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.passTheBomb:
      return PassTheBombScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.stroopTrap:
      return StroopTrapScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.oddOneOut:
      return OddOneOutScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.spinWheel:
      return SpinWheelScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.triviaBlitz:
      return TriviaBlitzScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );

    // Sports & Skill (15)
    case GameId.miniGolf:
      return MiniGolfScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.tableTennis:
      return TableTennisScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.airHockey:
      return AirHockeyScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.basketball:
      return BasketballScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.penaltyShootout:
      return PenaltyShootoutScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.bowling:
      return BowlingScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.darts:
      return DartsScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.pool:
      return PoolScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.carrom:
      return CarromScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.targetPractice:
      return TargetPracticeScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.curling:
      return CurlingScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.discGolf:
      return DiscGolfScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.paperToss:
      return PaperTossScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.knifeHit:
      return KnifeHitScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
    case GameId.shuffleboard:
      return ShuffleboardScreen(
        cache: cache,
        initialSnapshot: initialSnapshot,
        launchConfig: launchConfig,
        onChangeMode: handleChangeMode,
      );
  }
}
