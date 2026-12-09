# Pass & Play Arcade

A 100% offline, multi-device responsive Flutter arcade built for instant **open-and-play** local multiplayer (Pass & Play) with tactile neon animations and persistent mobile cache history.

## Included Offline Games
1. **Chain Reaction** (2–4 Players Pass & Play) — Critical-mass orb explosions and domino chain reactions.
2. **Neon Connect Four** (2P Pass & Play or vs AI) — Gravity-bounce disc drops with Alpha-Beta tactical bot.
3. **Othello / Reversi** (2P Pass & Play or vs AI) — Staggered 3D-flipping territory control.
4. **Dots & Boxes** (2–4 Players Pass & Play) — Laser edge snapping, box capture bursts, and bonus turns.
5. **Ultimate Tic-Tac-Toe** (2P Pass & Play or vs AI) — 9-board meta-strategy with guided target highlights.
6. **Memory Match** (2–4 Players Pass & Play) — 3D-flip neon pairs with bonus turns on matches.
7. **Mancala Pit** (2P Pass & Play or vs AI) — Animated seed-sowing with store bonus turns and opposite-pit captures.
8. **Neon Checkers** (2P Pass & Play or vs AI) — Diagonal jump chains, King promotion, and Alpha-Beta AI.

## Local Mobile Cache
- Every move automatically saves the match snapshot to device storage (`shared_preferences`).
- Tracks **Last Played Game** and a full **Recent History** log offline.
- Optional **Auto-Resume on Launch** setting jumps straight back into your last unfinished game.

## Running the App
If platform runner folders (`android/`, `ios/`, `windows/`, `web/`) are not yet generated in this workspace, generate them once without touching `lib/` or `pubspec.yaml`:

```bash
flutter create . --project-name pass_play_arcade
flutter pub get
flutter run
```

To run the unit & widget test suite:

```bash
flutter test
```
