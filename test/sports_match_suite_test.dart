import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pass_play_arcade/core/cache/game_cache_service.dart';
import 'package:pass_play_arcade/core/models/game_meta.dart';
import 'package:pass_play_arcade/games/sports/sports_match_suite.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Sports Match Suite Screens', () {
    Future<AppCacheController> makeCache() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      return AppCacheController.load();
    }

    testWidgets(
      'renders all 4 screens cleanly at 360px phone and 1100px tablet and disposes cleanly',
      (tester) async {
        final cache = await makeCache();

        for (final vsBot in const <bool>[false, true]) {
          final cfg = GameLaunchConfig(
            isPassAndPlay: !vsBot,
            playerCount: 2,
            playerNames: const <String>['Alice', 'Bob'],
            difficulty: BotDifficulty.superHard,
          );

          final builders = <Widget Function()>[
            () => PenaltyShootoutScreen(cache: cache, launchConfig: cfg),
            () => BowlingScreen(cache: cache, launchConfig: cfg),
            () => PoolScreen(cache: cache, launchConfig: cfg),
            () => CarromScreen(cache: cache, launchConfig: cfg),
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
        }

        // Unmount cleanly to verify all Tickers, AnimationControllers & Timers dispose.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}
