import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/game_meta.dart';
import '../theme/arcade_theme.dart';
import '../theme/game_themes.dart';

/// Custom crisp vector emblem rendered uniquely for all 105 CYBUS games.
class GameArtwork extends StatelessWidget {
  const GameArtwork({
    super.key,
    required this.gameId,
    this.size = 48,
    this.showBorder = true,
  });

  final GameId gameId;
  final double size;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final theme = GameThemes.of(gameId);
    final meta = GameCatalog.byId(gameId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            theme.primary.withValues(alpha: 0.28),
            theme.secondary.withValues(alpha: 0.16),
            theme.bgBottom.withValues(alpha: 0.85),
          ],
        ),
        border: showBorder
            ? Border.all(
                color: theme.primary.withValues(alpha: 0.52),
                width: 1.35,
              )
            : null,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: theme.primary.withValues(alpha: 0.18),
            blurRadius: size * 0.28,
            spreadRadius: -2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: CustomPaint(
          painter: _GameArtworkPainter(
            meta: meta,
            theme: theme,
          ),
        ),
      ),
    );
  }
}

/// Wide per-game hero artwork cover used on Featured cards and Game Launch screens.
class GameCoverBanner extends StatelessWidget {
  const GameCoverBanner({
    super.key,
    required this.gameId,
    this.height = 140,
    this.borderRadius = 22,
    this.badge,
  });

  final GameId gameId;
  final double height;
  final double borderRadius;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final theme = GameThemes.of(gameId);
    final meta = GameCatalog.byId(gameId);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: theme.bannerGradient,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: theme.primary.withValues(alpha: 0.35),
          ),
        ),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _CoverAtmospherePainter(theme: theme, seed: gameId.index),
              ),
            ),
            Positioned(
              right: -height * 0.08,
              top: height * 0.08,
              bottom: height * 0.08,
              child: Opacity(
                opacity: 0.92,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: GameArtwork(
                    gameId: gameId,
                    size: height * 0.84,
                    showBorder: true,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: theme.bgBottom.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: theme.primary.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          meta.category.label.toUpperCase(),
                          style: TextStyle(
                            color: theme.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ),
                      if (badge != null) ...<Widget>[
                        const SizedBox(width: 8),
                        badge!,
                      ],
                    ],
                  ),
                  Flexible(
                    child: FractionallySizedBox(
                      widthFactor: 0.7,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            meta.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ArcadeColors.textPrimary,
                              fontSize: height < 126 ? 18 : 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            meta.subtitle,
                            maxLines: height < 126 ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ArcadeColors.textSecondary
                                  .withValues(alpha: 0.92),
                              fontSize: 12,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverAtmospherePainter extends CustomPainter {
  _CoverAtmospherePainter({required this.theme, required this.seed});

  final GameVisualTheme theme;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Paint()
      ..color = theme.primary.withValues(alpha: 0.14)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26);
    final p2 = Paint()
      ..color = theme.secondary.withValues(alpha: 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24);
    canvas.drawCircle(
      Offset(size.width * 0.22, size.height * 0.85),
      size.height * 0.55,
      p1,
    );
    canvas.drawCircle(
      Offset(size.width * 0.85, size.height * 0.25),
      size.height * 0.5,
      p2,
    );

    final gridPaint = Paint()
      ..color = theme.tertiary.withValues(alpha: 0.1)
      ..strokeWidth = 1;
    final step = 22.0 + (seed % 4) * 4.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + 18, size.height), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CoverAtmospherePainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.theme.primary != theme.primary;
}

class _GameArtworkPainter extends CustomPainter {
  _GameArtworkPainter({required this.meta, required this.theme});

  final GameMeta meta;
  final GameVisualTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.35;
    final p1 = theme.primary;
    final p2 = theme.secondary;
    final p3 = theme.tertiary;

    final stroke1 = Paint()
      ..color = p1
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, size.width * 0.042)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final stroke2 = Paint()
      ..color = p2
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.width * 0.038)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill1 = Paint()..color = p1;
    final fill2 = Paint()..color = p2;
    final fill3 = Paint()..color = p3;
    final dim = Paint()..color = Colors.white.withValues(alpha: 0.15);

    switch (meta.id) {
      // ================= CLASSIC BOARD (15) =================
      case GameId.chess:
        // Knight / king crest + chessboard check base
        _drawMiniBoard(canvas, c, r * 1.65, 2, p1.withValues(alpha: 0.22));
        _drawCrown(canvas, c + Offset(0, -r * 0.15), r * 0.55, p1);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: c + Offset(0, r * 0.48), width: r * 1.0, height: r * 0.24),
            const Radius.circular(3),
          ),
          fill2,
        );
      case GameId.checkers:
        canvas.drawCircle(c + Offset(-r * 0.15, r * 0.12), r * 0.62, fill2);
        canvas.drawCircle(c, r * 0.64, fill1);
        canvas.drawCircle(
          c,
          r * 0.42,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        _drawCrown(canvas, c, r * 0.3, p3);
      case GameId.ludo:
        final q = r * 0.46;
        final s = r * 0.66;
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-q, -q), width: s, height: s),
                const Radius.circular(4)),
            Paint()..color = ArcadeColors.coral);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(q, -q), width: s, height: s),
                const Radius.circular(4)),
            Paint()..color = ArcadeColors.cyan);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-q, q), width: s, height: s),
                const Radius.circular(4)),
            Paint()..color = ArcadeColors.amber);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(q, q), width: s, height: s),
                const Radius.circular(4)),
            Paint()..color = ArcadeColors.emerald);
        _drawDiamond(canvas, c, r * 0.35, Colors.white);
      case GameId.snakesLadders:
        // Diagonal ladder + curved neon snake
        final lPaint = Paint()
          ..color = p2
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(c + Offset(-r * 0.6, r * 0.65),
            c + Offset(-r * 0.1, -r * 0.65), lPaint);
        canvas.drawLine(c + Offset(-r * 0.25, r * 0.72),
            c + Offset(r * 0.25, -r * 0.58), lPaint);
        for (int i = -1; i <= 1; i++) {
          canvas.drawLine(
              c + Offset(-r * 0.35 + i * r * 0.14, -i * r * 0.32),
              c + Offset(i * r * 0.14, -i * r * 0.32 + r * 0.08),
              lPaint);
        }
        final snake = Path()
          ..moveTo(c.dx + r * 0.15, c.dy + r * 0.65)
          ..quadraticBezierTo(c.dx + r * 0.85, c.dy + r * 0.15, c.dx + r * 0.3,
              c.dy - r * 0.1)
          ..quadraticBezierTo(c.dx - r * 0.15, c.dy - r * 0.3, c.dx + r * 0.55,
              c.dy - r * 0.65);
        canvas.drawPath(snake, stroke1);
        canvas.drawCircle(c + Offset(r * 0.58, -r * 0.66), r * 0.16, fill1);
      case GameId.ticTacToe:
        _drawTicTacGrid(canvas, c, r * 1.65, stroke1, fill2);
      case GameId.connectFour:
        final step = r * 0.58;
        for (int row = -1; row <= 1; row++) {
          for (int col = -1; col <= 1; col++) {
            final pos = c + Offset(col * step, row * step);
            final paint = (row == 1 && col == -1) ||
                    (row == 0 && col == 0) ||
                    (row == -1 && col == 1)
                ? fill1
                : ((row == 1 && col == 0) || (row == 1 && col == 1)
                    ? fill2
                    : dim);
            canvas.drawCircle(pos, r * 0.22, paint);
          }
        }
      case GameId.nineMensMorris:
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 1.65, height: r * 1.65),
            stroke1);
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 0.95, height: r * 0.95),
            stroke2);
        canvas.drawCircle(c + Offset(-r * 0.82, -r * 0.82), r * 0.16, fill1);
        canvas.drawCircle(c + Offset(0, -r * 0.82), r * 0.16, fill1);
        canvas.drawCircle(c + Offset(r * 0.82, -r * 0.82), r * 0.16, fill1);
        canvas.drawCircle(c + Offset(-r * 0.48, r * 0.48), r * 0.16, fill2);
      case GameId.othello:
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 1.7, height: r * 1.7),
            Paint()
              ..color = p1.withValues(alpha: 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
        final off = r * 0.42;
        canvas.drawCircle(c + Offset(-off, -off), r * 0.28, fill1);
        canvas.drawCircle(c + Offset(off, off), r * 0.28, fill1);
        canvas.drawCircle(c + Offset(off, -off), r * 0.28, fill2);
        canvas.drawCircle(c + Offset(-off, off), r * 0.28, fill2);
      case GameId.mancala:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: r * 1.85, height: r * 1.05),
              Radius.circular(r * 0.52)),
          stroke1,
        );
        canvas.drawCircle(c + Offset(-r * 0.46, -r * 0.12), r * 0.18, fill1);
        canvas.drawCircle(c + Offset(0, r * 0.14), r * 0.18, fill2);
        canvas.drawCircle(c + Offset(r * 0.46, -r * 0.08), r * 0.18, fill3);
      case GameId.backgammon:
        for (int i = -1; i <= 1; i++) {
          final bx = c.dx + i * r * 0.52;
          final tri = Path()
            ..moveTo(bx - r * 0.22, c.dy - r * 0.78)
            ..lineTo(bx + r * 0.22, c.dy - r * 0.78)
            ..lineTo(bx, c.dy + r * 0.12)
            ..close();
          canvas.drawPath(tri, i.isEven ? fill1 : fill2);
        }
        canvas.drawCircle(c + Offset(-r * 0.52, r * 0.52), r * 0.22, fill1);
        canvas.drawCircle(c + Offset(r * 0.52, r * 0.52), r * 0.22, fill2);
      case GameId.foxAndHounds:
        _drawMiniBoard(canvas, c, r * 1.65, 3, p1.withValues(alpha: 0.18));
        canvas.drawCircle(c + Offset(0, -r * 0.48), r * 0.24, fill2);
        canvas.drawCircle(c + Offset(-r * 0.5, r * 0.5), r * 0.2, fill1);
        canvas.drawCircle(c + Offset(0, r * 0.5), r * 0.2, fill1);
        canvas.drawCircle(c + Offset(r * 0.5, r * 0.5), r * 0.2, fill1);
      case GameId.halma:
        for (int row = 0; row < 3; row++) {
          for (int col = 0; col <= row; col++) {
            final pt = c +
                Offset(
                  (col - row / 2) * r * 0.52,
                  (row - 1) * r * 0.48,
                );
            canvas.drawCircle(pt, r * 0.18, row == 0 ? fill2 : fill1);
          }
        }
      case GameId.tafl:
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 1.6, height: r * 1.6),
            stroke2);
        _drawCrown(canvas, c, r * 0.38, p3);
        canvas.drawCircle(c + Offset(0, -r * 0.65), r * 0.14, fill1);
        canvas.drawCircle(c + Offset(0, r * 0.65), r * 0.14, fill1);
        canvas.drawCircle(c + Offset(-r * 0.65, 0), r * 0.14, fill1);
        canvas.drawCircle(c + Offset(r * 0.65, 0), r * 0.14, fill1);
      case GameId.fourFieldKono:
        final step = r * 0.55;
        for (int row = -1; row <= 1; row++) {
          for (int col = -1; col <= 1; col++) {
            canvas.drawCircle(c + Offset(col * step, row * step), r * 0.18,
                row < 0 ? fill1 : (row > 0 ? fill2 : dim));
          }
        }
      case GameId.seega:
        _drawMiniBoard(canvas, c, r * 1.6, 3, p2.withValues(alpha: 0.2));
        canvas.drawLine(c + Offset(-r * 0.45, -r * 0.45),
            c + Offset(r * 0.45, r * 0.45), stroke1);
        canvas.drawCircle(c + Offset(-r * 0.45, r * 0.45), r * 0.2, fill1);
        canvas.drawCircle(c + Offset(r * 0.45, -r * 0.45), r * 0.2, fill2);

      // ================= CARD GAMES (15) =================
      case GameId.solitaire:
        _drawStackedCards(canvas, c, r, p1, p2, p3, cascade: true);
      case GameId.crazyEights:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawText(canvas, '8', c + Offset(r * 0.22, -r * 0.08), r * 0.65, p1);
      case GameId.hearts:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawHeart(canvas, c + Offset(r * 0.22, -r * 0.08), r * 0.34, p1);
      case GameId.spades:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawSpade(canvas, c + Offset(r * 0.22, -r * 0.08), r * 0.34, p1);
      case GameId.warCard:
        _drawCardPair(canvas, c, r, p1, p2);
        canvas.drawLine(c + Offset(-r * 0.35, -r * 0.35),
            c + Offset(r * 0.45, r * 0.45), stroke2);
        canvas.drawLine(c + Offset(r * 0.45, -r * 0.35),
            c + Offset(-r * 0.35, r * 0.45), stroke1);
      case GameId.goFish:
        _drawCardPair(canvas, c, r, p1, p2);
        canvas.drawOval(
            Rect.fromCenter(
                center: c + Offset(r * 0.18, -r * 0.06),
                width: r * 0.56,
                height: r * 0.32),
            fill1);
      case GameId.oldMaid:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawCrown(canvas, c + Offset(r * 0.22, -r * 0.08), r * 0.32, p3);
      case GameId.memoryDuel:
        final b = r * 0.68;
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-r * 0.42, -r * 0.42), width: b, height: b),
                const Radius.circular(4)),
            fill1);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(r * 0.42, r * 0.42), width: b, height: b),
                const Radius.circular(4)),
            fill1);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(r * 0.42, -r * 0.42), width: b, height: b),
                const Radius.circular(4)),
            dim);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-r * 0.42, r * 0.42), width: b, height: b),
                const Radius.circular(4)),
            dim);
      case GameId.rummy:
        _drawStackedCards(canvas, c, r, p1, p2, p3, cascade: false);
      case GameId.blackjack:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawText(canvas, '21', c + Offset(r * 0.22, -r * 0.08), r * 0.48, p3);
      case GameId.spitDuel:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawBolt(canvas, c + Offset(r * 0.22, -r * 0.08), r * 0.32, fill1, stroke1);
      case GameId.president:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawCrown(canvas, c + Offset(r * 0.22, -r * 0.45), r * 0.3, p3);
      case GameId.pokerDraw:
        _drawStackedCards(canvas, c, r, p1, p2, p3, cascade: true);
        _drawDiamond(canvas, c, r * 0.26, p1);
      case GameId.highLow:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawArrow(canvas, c + Offset(-r * 0.22, -r * 0.1), r * 0.35, true, p1);
        _drawArrow(canvas, c + Offset(r * 0.25, r * 0.12), r * 0.35, false, p2);
      case GameId.thirtyOne:
        _drawCardPair(canvas, c, r, p1, p2);
        _drawText(canvas, '31', c + Offset(r * 0.22, -r * 0.08), r * 0.48, p1);

      // ================= PUZZLE & BRAIN (15) =================
      case GameId.sudoku:
        _drawSudokuGrid(canvas, c, r * 1.65, stroke1);
        _drawText(canvas, '9', c + Offset(-r * 0.28, -r * 0.28), r * 0.42, p2);
        _drawText(canvas, '4', c + Offset(r * 0.28, r * 0.28), r * 0.42, p1);
      case GameId.game2048:
        _draw2x2Tiles(canvas, c, r, p1, p2, 0);
        _drawText(canvas, '2K', c, r * 0.56, Colors.white);
      case GameId.minesweeper:
        canvas.drawCircle(c + Offset(0, r * 0.08), r * 0.46, fill2);
        for (int i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(
            c + Offset(0, r * 0.08) + Offset(math.cos(a), math.sin(a)) * r * 0.4,
            c + Offset(0, r * 0.08) + Offset(math.cos(a), math.sin(a)) * r * 0.72,
            stroke1,
          );
        }
        canvas.drawCircle(c + Offset(-r * 0.14, -r * 0.04), r * 0.12, fill3);
      case GameId.wordSearch:
        _drawSudokuGrid(canvas, c, r * 1.6, dim..style = PaintingStyle.stroke);
        canvas.drawLine(c + Offset(-r * 0.55, -r * 0.55),
            c + Offset(r * 0.55, r * 0.55), stroke1..strokeWidth = 4.0);
      case GameId.hangman:
        canvas.drawLine(c + Offset(-r * 0.65, r * 0.75),
            c + Offset(-r * 0.1, r * 0.75), stroke2);
        canvas.drawLine(c + Offset(-r * 0.45, r * 0.75),
            c + Offset(-r * 0.45, -r * 0.75), stroke2);
        canvas.drawLine(c + Offset(-r * 0.45, -r * 0.75),
            c + Offset(r * 0.28, -r * 0.75), stroke2);
        canvas.drawCircle(c + Offset(r * 0.28, -r * 0.28), r * 0.24, stroke1);
        canvas.drawLine(c + Offset(r * 0.28, -r * 0.04),
            c + Offset(r * 0.28, r * 0.48), stroke1);
      case GameId.mastermind:
        final cols = [p1, p2, p3, Colors.white];
        for (int i = 0; i < 4; i++) {
          canvas.drawCircle(
            c + Offset((i - 1.5) * r * 0.46, 0),
            r * 0.19,
            Paint()..color = cols[i],
          );
        }
      case GameId.calcudoku:
        _draw2x2Tiles(canvas, c, r, p1, p2, 1);
        _drawText(canvas, '+', c + Offset(-r * 0.4, -r * 0.4), r * 0.42, p3);
        _drawText(canvas, '=', c + Offset(r * 0.4, r * 0.4), r * 0.42, p1);
      case GameId.slidingPuzzle:
        _draw2x2Tiles(canvas, c, r, p1, p2, 2, skipLast: true);
      case GameId.matchstickPuzzle:
        for (int i = -1; i <= 1; i++) {
          final x = c.dx + i * r * 0.45;
          canvas.drawLine(
              Offset(x, c.dy - r * 0.45), Offset(x, c.dy + r * 0.6), stroke2);
          canvas.drawCircle(Offset(x, c.dy - r * 0.55), r * 0.14, fill1);
        }
      case GameId.patternMemory:
        _drawHexRing(canvas, c, r * 0.65, stroke1, fill2);
      case GameId.nonogram:
        final step = r * 0.5;
        for (int y = -1; y <= 1; y++) {
          for (int x = -1; x <= 1; x++) {
            final filled = (x == 0 || y == 0);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(
                      center: c + Offset(x * step, y * step),
                      width: r * 0.38,
                      height: r * 0.38),
                  const Radius.circular(2)),
              filled ? fill1 : dim,
            );
          }
        }
      case GameId.lightsOut:
        canvas.drawCircle(c, r * 0.5, fill1);
        canvas.drawCircle(c, r * 0.78, stroke2);
      case GameId.wordGuess5:
        for (int i = -1; i <= 1; i++) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: c + Offset(i * r * 0.56, 0),
                    width: r * 0.46,
                    height: r * 0.62),
                const Radius.circular(4)),
            i == 0 ? fill1 : (i == 1 ? fill2 : dim),
          );
        }
      case GameId.waterSort:
        for (int i = -1; i <= 1; i += 2) {
          final x = c.dx + i * r * 0.42;
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(x, c.dy), width: r * 0.52, height: r * 1.35),
                const Radius.circular(8)),
            stroke1,
          );
          canvas.drawRect(
              Rect.fromLTWH(x - r * 0.2, c.dy + r * 0.1, r * 0.4, r * 0.45),
              i < 0 ? fill1 : fill2);
        }
      case GameId.colorFlood:
        canvas.drawRect(
            Rect.fromLTWH(c.dx - r * 0.8, c.dy - r * 0.8, r * 0.8, r * 0.8),
            fill1);
        canvas.drawRect(
            Rect.fromLTWH(c.dx, c.dy - r * 0.8, r * 0.8, r * 0.8), fill2);
        canvas.drawRect(
            Rect.fromLTWH(c.dx - r * 0.8, c.dy, r * 0.8, r * 0.8), fill3);
        canvas.drawRect(Rect.fromLTWH(c.dx, c.dy, r * 0.8, r * 0.8), dim);

      // ================= STRATEGY GAMES (15) =================
      case GameId.dotsAndBoxes:
        final rect =
            Rect.fromCenter(center: c, width: r * 1.35, height: r * 1.35);
        canvas.drawRect(rect, Paint()..color = p1.withValues(alpha: 0.25));
        canvas.drawRect(rect, stroke1);
        for (final pt in [
          rect.topLeft,
          rect.topRight,
          rect.bottomLeft,
          rect.bottomRight
        ]) {
          canvas.drawCircle(pt, r * 0.13, Paint()..color = Colors.white);
        }
      case GameId.chainReaction:
        canvas.drawCircle(c, r * 0.85, stroke1);
        canvas.drawCircle(c + Offset(-r * 0.34, -r * 0.16), r * 0.27, fill1);
        canvas.drawCircle(c + Offset(r * 0.34, -r * 0.1), r * 0.24, fill2);
        canvas.drawCircle(c + Offset(0, r * 0.34), r * 0.25, fill3);
      case GameId.ultimateTicTacToe:
        _drawTicTacGrid(canvas, c, r * 1.7, stroke1, fill2);
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 0.56, height: r * 0.56),
            stroke2);
      case GameId.nim:
        for (int row = 0; row < 3; row++) {
          for (int col = 0; col <= row; col++) {
            canvas.drawCircle(
                c + Offset((col - row / 2) * r * 0.48, (row - 1) * r * 0.46),
                r * 0.16,
                fill1);
          }
        }
      case GameId.battleship:
        canvas.drawCircle(c, r * 0.84, stroke1);
        canvas.drawCircle(c, r * 0.45, stroke2);
        canvas.drawLine(c + Offset(-r * 0.9, 0), c + Offset(r * 0.9, 0), dim..strokeWidth = 1.5);
        canvas.drawLine(c + Offset(0, -r * 0.9), c + Offset(0, r * 0.9), dim);
        canvas.drawCircle(c + Offset(r * 0.35, -r * 0.25), r * 0.16, fill2);
      case GameId.hex:
        _drawHexRing(canvas, c, r * 0.72, stroke1, fill2);
      case GameId.gomoku:
        _drawMiniBoard(canvas, c, r * 1.5, 3, dim.color);
        for (int i = -1; i <= 1; i++) {
          canvas.drawCircle(
              c + Offset(i * r * 0.42, -i * r * 0.42), r * 0.18, fill1);
        }
        canvas.drawCircle(c + Offset(-r * 0.42, r * 0.42), r * 0.18, fill2);
      case GameId.pathDuel:
        final path = Path()
          ..moveTo(c.dx - r * 0.72, c.dy + r * 0.6)
          ..lineTo(c.dx - r * 0.15, c.dy + r * 0.6)
          ..lineTo(c.dx - r * 0.15, c.dy - r * 0.55)
          ..lineTo(c.dx + r * 0.7, c.dy - r * 0.55);
        canvas.drawPath(path, stroke1);
        canvas.drawCircle(c + Offset(r * 0.7, -r * 0.55), r * 0.2, fill2);
      case GameId.towerOfHanoi:
        canvas.drawLine(c + Offset(0, -r * 0.7), c + Offset(0, r * 0.6), dim..strokeWidth = 3);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(0, r * 0.42), width: r * 1.5, height: r * 0.24),
                const Radius.circular(4)),
            fill1);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(0, r * 0.08), width: r * 1.05, height: r * 0.24),
                const Radius.circular(4)),
            fill2);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(0, -r * 0.26), width: r * 0.62, height: r * 0.24),
                const Radius.circular(4)),
            fill3);
      case GameId.pegSolitaire:
        for (final off in [
          Offset(0, -r * 0.52),
          Offset(-r * 0.52, 0),
          Offset(r * 0.52, 0),
          Offset(0, r * 0.52),
        ]) {
          canvas.drawCircle(c + off, r * 0.18, fill1);
        }
        canvas.drawCircle(c, r * 0.18, stroke2);
      case GameId.domineering:
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-r * 0.36, 0), width: r * 0.45, height: r * 1.1),
                const Radius.circular(4)),
            fill1);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(r * 0.3, r * 0.25), width: r * 0.9, height: r * 0.42),
                const Radius.circular(4)),
            fill2);
      case GameId.chomp:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: r * 1.45, height: r * 1.15),
              const Radius.circular(5)),
          fill2,
        );
        canvas.drawCircle(
            c + Offset(r * 0.55, -r * 0.45), r * 0.42, Paint()..color = theme.bgBottom);
      case GameId.ataxx:
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 1.5, height: r * 1.5),
            stroke1);
        canvas.drawCircle(c + Offset(-r * 0.42, -r * 0.42), r * 0.22, fill1);
        canvas.drawCircle(c + Offset(r * 0.42, r * 0.42), r * 0.22, fill2);
      case GameId.breakthrough:
        _drawMiniBoard(canvas, c, r * 1.5, 3, p1.withValues(alpha: 0.18));
        _drawArrow(canvas, c, r * 0.55, true, p1);
      case GameId.isola:
        _drawMiniBoard(canvas, c, r * 1.5, 3, p2.withValues(alpha: 0.2));
        canvas.drawCircle(c, r * 0.28, fill1);

      // ================= ARCADE & REFLEX (15) =================
      case GameId.pong:
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-r * 0.72, -r * 0.15), width: r * 0.24, height: r * 0.85),
                const Radius.circular(4)),
            fill1);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(r * 0.72, r * 0.15), width: r * 0.24, height: r * 0.85),
                const Radius.circular(4)),
            fill2);
        canvas.drawCircle(c, r * 0.2, Paint()..color = Colors.white);
      case GameId.breakout:
        for (int i = -1; i <= 1; i++) {
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: c + Offset(i * r * 0.58, -r * 0.55), width: r * 0.48, height: r * 0.22),
                  const Radius.circular(2)),
              i == 0 ? fill2 : fill1);
        }
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(0, r * 0.62), width: r * 1.0, height: r * 0.2),
                const Radius.circular(4)),
            fill3);
        canvas.drawCircle(c, r * 0.18, Paint()..color = Colors.white);
      case GameId.snake:
        final sPath = Path()
          ..moveTo(c.dx - r * 0.68, c.dy + r * 0.42)
          ..lineTo(c.dx, c.dy + r * 0.42)
          ..lineTo(c.dx, c.dy - r * 0.35)
          ..lineTo(c.dx + r * 0.62, c.dy - r * 0.35);
        canvas.drawPath(sPath, stroke1..strokeWidth = r * 0.32);
        canvas.drawCircle(c + Offset(-r * 0.5, -r * 0.45), r * 0.2, fill2);
      case GameId.flappy:
        canvas.drawRect(
            Rect.fromLTWH(c.dx + r * 0.3, c.dy - r * 0.88, r * 0.38, r * 0.58),
            fill2);
        canvas.drawRect(
            Rect.fromLTWH(c.dx + r * 0.3, c.dy + r * 0.28, r * 0.38, r * 0.6),
            fill2);
        canvas.drawCircle(c + Offset(-r * 0.3, -r * 0.05), r * 0.34, fill1);
        canvas.drawCircle(c + Offset(-r * 0.18, -r * 0.14), r * 0.09, Paint()..color = Colors.white);
      case GameId.brickShooter:
        for (int i = -1; i <= 1; i++) {
          canvas.drawRect(
              Rect.fromCenter(center: c + Offset(i * r * 0.52, -r * 0.52), width: r * 0.42, height: r * 0.28),
              fill2);
        }
        canvas.drawCircle(c + Offset(0, r * 0.05), r * 0.14, fill3);
        _drawTriangle(canvas, c + Offset(0, r * 0.62), r * 0.36, fill1);
      case GameId.reactionTest:
        _drawBolt(canvas, c, r * 0.85, fill1, stroke1);
      case GameId.whackAMole:
        canvas.drawOval(
            Rect.fromCenter(center: c + Offset(0, r * 0.45), width: r * 1.45, height: r * 0.42),
            dim);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(0, r * 0.1), width: r * 0.82, height: r * 0.82),
                Radius.circular(r * 0.41)),
            fill1);
        canvas.drawCircle(c + Offset(-r * 0.15, -r * 0.04), r * 0.08, Paint()..color = Colors.white);
        canvas.drawCircle(c + Offset(r * 0.15, -r * 0.04), r * 0.08, Paint()..color = Colors.white);
      case GameId.colorSwitch:
        final ringR = r * 0.68;
        final rect = Rect.fromCircle(center: c, radius: ringR);
        final arcPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.24
          ..strokeCap = StrokeCap.butt;
        canvas.drawArc(rect, 0, math.pi * 0.65, false, arcPaint..color = p1);
        canvas.drawArc(rect, math.pi * 0.68, math.pi * 0.65, false, arcPaint..color = p2);
        canvas.drawArc(rect, math.pi * 1.36, math.pi * 0.62, false, arcPaint..color = p3);
        canvas.drawCircle(c, r * 0.22, fill1);
      case GameId.endlessRunner:
        canvas.drawLine(c + Offset(-r * 0.85, r * 0.55),
            c + Offset(r * 0.85, r * 0.55), stroke2);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(-r * 0.35, -r * 0.05), width: r * 0.48, height: r * 0.55),
                const Radius.circular(5)),
            fill1);
        _drawTriangle(canvas, c + Offset(r * 0.45, r * 0.35), r * 0.32, fill2);
      case GameId.avoidObstacles:
        _drawTriangle(canvas, c + Offset(-r * 0.45, -r * 0.35), r * 0.32, fill2);
        _drawTriangle(canvas, c + Offset(r * 0.45, -r * 0.25), r * 0.32, fill2);
        canvas.drawCircle(c + Offset(0, r * 0.42), r * 0.3, fill1);
      case GameId.spaceInvaders:
        final step = r * 0.3;
        final pts = [
          [-2, -1], [2, -1], [-1, 0], [0, 0], [1, 0],
          [-2, 1], [-1, 1], [1, 1], [2, 1],
        ];
        for (final pt in pts) {
          canvas.drawRect(
              Rect.fromCenter(
                  center: c + Offset(pt[0] * step, pt[1] * step),
                  width: step * 0.85,
                  height: step * 0.85),
              fill1);
        }
      case GameId.asteroidBlaster:
        _drawHexRing(canvas, c + Offset(r * 0.36, -r * 0.34), r * 0.36, stroke2, fill2);
        _drawTriangle(canvas, c + Offset(-r * 0.35, r * 0.35), r * 0.4, fill1);
      case GameId.stackTower:
        for (int i = 0; i < 4; i++) {
          final w = r * (1.5 - i * 0.26);
          canvas.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(
                      center: c + Offset(i.isEven ? -r * 0.08 : r * 0.08, r * 0.55 - i * r * 0.34),
                      width: w,
                      height: r * 0.25),
                  const Radius.circular(3)),
              i.isEven ? fill1 : fill2);
        }
      case GameId.fruitSlice:
        canvas.drawCircle(c, r * 0.55, fill2);
        canvas.drawLine(c + Offset(-r * 0.78, r * 0.72),
            c + Offset(r * 0.78, -r * 0.72), Paint()..color = Colors.white..strokeWidth = 2.6);
      case GameId.pacMaze:
        canvas.drawArc(
          Rect.fromCircle(center: c + Offset(-r * 0.15, 0), radius: r * 0.58),
          0.5,
          2 * math.pi - 1.0,
          true,
          fill3,
        );
        canvas.drawCircle(c + Offset(r * 0.55, 0), r * 0.14, fill1);

      // ================= PARTY & MULTIPLAYER (15) =================
      case GameId.charades:
        _drawMaskIcon(canvas, c, r, p1, p2);
      case GameId.quickDraw:
        canvas.drawLine(c + Offset(-r * 0.55, r * 0.55),
            c + Offset(r * 0.55, -r * 0.55), stroke1..strokeWidth = 4);
        canvas.drawCircle(c + Offset(r * 0.55, -r * 0.55), r * 0.16, fill2);
      case GameId.wordGuess:
        _drawText(canvas, 'A?', c, r * 0.78, p1);
      case GameId.truthOrDare:
        _drawDiamond(canvas, c + Offset(-r * 0.38, 0), r * 0.34, p1);
        _drawBolt(canvas, c + Offset(r * 0.38, 0), r * 0.42, fill2, stroke2);
      case GameId.fastTap:
        canvas.drawCircle(c, r * 0.75, stroke2);
        canvas.drawCircle(c, r * 0.44, fill1);
      case GameId.memoryChallenge:
        for (int i = 0; i < 4; i++) {
          final a = i * math.pi / 2 + math.pi / 4;
          canvas.drawCircle(
              c + Offset(math.cos(a), math.sin(a)) * r * 0.48,
              r * 0.25,
              Paint()..color = ArcadeColors.playerColors[i]);
        }
      case GameId.emojiGuess:
        canvas.drawCircle(c, r * 0.68, fill3);
        canvas.drawArc(
            Rect.fromCenter(center: c + Offset(0, r * 0.08), width: r * 0.72, height: r * 0.5),
            0.2,
            math.pi - 0.4,
            false,
            Paint()
              ..color = theme.bgBottom
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4);
      case GameId.numberGuess:
        _drawText(canvas, '77', c, r * 0.74, p1);
      case GameId.rockPaperScissors:
        canvas.drawCircle(c + Offset(-r * 0.42, -r * 0.28), r * 0.24, fill1);
        canvas.drawRect(
            Rect.fromCenter(center: c + Offset(r * 0.42, -r * 0.28), width: r * 0.44, height: r * 0.44),
            fill2);
        _drawTriangle(canvas, c + Offset(0, r * 0.42), r * 0.34, fill3);
      case GameId.quickMath:
        _drawText(canvas, '×÷', c, r * 0.78, p1);
      case GameId.passTheBomb:
        canvas.drawCircle(c + Offset(0, r * 0.14), r * 0.58, fill2);
        canvas.drawLine(c + Offset(r * 0.2, -r * 0.4),
            c + Offset(r * 0.55, -r * 0.72), stroke1);
        canvas.drawCircle(c + Offset(r * 0.58, -r * 0.75), r * 0.16, fill3);
      case GameId.stroopTrap:
        canvas.drawCircle(c + Offset(-r * 0.35, 0), r * 0.34, fill1);
        canvas.drawCircle(c + Offset(r * 0.35, 0), r * 0.34, fill2);
      case GameId.oddOneOut:
        canvas.drawCircle(c + Offset(-r * 0.45, -r * 0.38), r * 0.22, fill1);
        canvas.drawCircle(c + Offset(r * 0.45, -r * 0.38), r * 0.22, fill1);
        canvas.drawCircle(c + Offset(-r * 0.45, r * 0.38), r * 0.22, fill1);
        _drawDiamond(canvas, c + Offset(r * 0.45, r * 0.38), r * 0.26, p2);
      case GameId.spinWheel:
        canvas.drawCircle(c, r * 0.72, stroke1);
        for (int i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          canvas.drawLine(
              c, c + Offset(math.cos(a), math.sin(a)) * r * 0.68, stroke2);
        }
        canvas.drawCircle(c, r * 0.2, Paint()..color = Colors.white);
      case GameId.triviaBlitz:
        _drawText(canvas, '?!', c, r * 0.82, p1);

      // ================= SPORTS & SKILL (15) =================
      case GameId.miniGolf:
        canvas.drawLine(c + Offset(-r * 0.2, r * 0.7),
            c + Offset(-r * 0.2, -r * 0.72), stroke2);
        final flag = Path()
          ..moveTo(c.dx - r * 0.2, c.dy - r * 0.72)
          ..lineTo(c.dx + r * 0.55, c.dy - r * 0.45)
          ..lineTo(c.dx - r * 0.2, c.dy - r * 0.18)
          ..close();
        canvas.drawPath(flag, fill1);
        canvas.drawCircle(c + Offset(r * 0.45, r * 0.58), r * 0.18, Paint()..color = Colors.white);
      case GameId.tableTennis:
        canvas.drawCircle(c + Offset(-r * 0.15, -r * 0.2), r * 0.5, fill1);
        canvas.drawLine(c + Offset(r * 0.15, r * 0.1),
            c + Offset(r * 0.58, r * 0.62), stroke2..strokeWidth = 4);
        canvas.drawCircle(c + Offset(r * 0.55, -r * 0.55), r * 0.18, fill3);
      case GameId.airHockey:
        canvas.drawCircle(c + Offset(-r * 0.42, 0), r * 0.32, fill1);
        canvas.drawCircle(c + Offset(r * 0.42, 0), r * 0.32, fill2);
        canvas.drawCircle(c, r * 0.18, Paint()..color = Colors.white);
      case GameId.basketball:
        canvas.drawCircle(c, r * 0.72, fill2);
        canvas.drawCircle(c, r * 0.72, stroke1);
        canvas.drawLine(c + Offset(-r * 0.72, 0), c + Offset(r * 0.72, 0),
            Paint()..color = theme.bgBottom..strokeWidth = 1.6);
        canvas.drawLine(c + Offset(0, -r * 0.72), c + Offset(0, r * 0.72),
            Paint()..color = theme.bgBottom..strokeWidth = 1.6);
      case GameId.penaltyShootout:
        canvas.drawRect(
            Rect.fromCenter(center: c + Offset(0, -r * 0.28), width: r * 1.5, height: r * 0.8),
            stroke2);
        canvas.drawCircle(c + Offset(0, r * 0.45), r * 0.28, Paint()..color = Colors.white);
        canvas.drawCircle(c + Offset(0, r * 0.45), r * 0.14, fill1);
      case GameId.bowling:
        canvas.drawCircle(c + Offset(-r * 0.25, -r * 0.15), r * 0.55, fill1);
        canvas.drawCircle(c + Offset(-r * 0.38, -r * 0.3), r * 0.08, Paint()..color = theme.bgBottom);
        canvas.drawCircle(c + Offset(-r * 0.18, -r * 0.32), r * 0.08, Paint()..color = theme.bgBottom);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c + Offset(r * 0.55, r * 0.2), width: r * 0.34, height: r * 0.85),
                const Radius.circular(6)),
            Paint()..color = Colors.white);
      case GameId.darts:
        canvas.drawCircle(c, r * 0.84, stroke1);
        canvas.drawCircle(c, r * 0.52, stroke2);
        canvas.drawCircle(c, r * 0.24, fill1);
      case GameId.pool:
        canvas.drawCircle(c, r * 0.74, fill1);
        canvas.drawCircle(c, r * 0.34, Paint()..color = Colors.white);
        _drawText(canvas, '8', c, r * 0.46, theme.bgBottom);
      case GameId.carrom:
        canvas.drawRect(
            Rect.fromCenter(center: c, width: r * 1.62, height: r * 1.62),
            stroke2);
        canvas.drawCircle(c, r * 0.28, fill1);
        canvas.drawCircle(c + Offset(-r * 0.55, -r * 0.55), r * 0.14, dim);
        canvas.drawCircle(c + Offset(r * 0.55, -r * 0.55), r * 0.14, dim);
        canvas.drawCircle(c + Offset(-r * 0.55, r * 0.55), r * 0.14, dim);
        canvas.drawCircle(c + Offset(r * 0.55, r * 0.55), r * 0.14, dim);
      case GameId.targetPractice:
        canvas.drawCircle(c, r * 0.8, stroke1);
        canvas.drawLine(c + Offset(-r * 0.95, 0), c + Offset(r * 0.95, 0), stroke2);
        canvas.drawLine(c + Offset(0, -r * 0.95), c + Offset(0, r * 0.95), stroke2);
        canvas.drawCircle(c, r * 0.22, fill1);
      case GameId.curling:
        canvas.drawCircle(c, r * 0.8, stroke2);
        canvas.drawCircle(c, r * 0.42, fill1);
        canvas.drawLine(c + Offset(-r * 0.25, -r * 0.55),
            c + Offset(r * 0.25, -r * 0.55), stroke1);
      case GameId.discGolf:
        canvas.drawOval(
            Rect.fromCenter(center: c, width: r * 1.5, height: r * 0.65), fill1);
        canvas.drawOval(
            Rect.fromCenter(center: c, width: r * 0.9, height: r * 0.35), stroke2);
      case GameId.paperToss:
        final bin = Path()
          ..moveTo(c.dx - r * 0.52, c.dy - r * 0.15)
          ..lineTo(c.dx + r * 0.52, c.dy - r * 0.15)
          ..lineTo(c.dx + r * 0.38, c.dy + r * 0.72)
          ..lineTo(c.dx - r * 0.38, c.dy + r * 0.72)
          ..close();
        canvas.drawPath(bin, stroke2);
        canvas.drawCircle(c + Offset(0, -r * 0.55), r * 0.25, Paint()..color = Colors.white);
      case GameId.knifeHit:
        canvas.drawCircle(c + Offset(0, -r * 0.15), r * 0.55, fill2);
        _drawTriangle(canvas, c + Offset(0, r * 0.58), r * 0.3, fill1);
      case GameId.shuffleboard:
        canvas.drawCircle(c + Offset(-r * 0.35, -r * 0.3), r * 0.28, fill1);
        canvas.drawCircle(c + Offset(r * 0.32, r * 0.25), r * 0.28, fill2);
        canvas.drawLine(c + Offset(-r * 0.75, r * 0.65),
            c + Offset(r * 0.75, -r * 0.65), stroke2);
    }
  }

  void _drawMiniBoard(Canvas canvas, Offset c, double side, int n, Color tint) {
    final rect = Rect.fromCenter(center: c, width: side, height: side);
    final cell = side / n;
    final p = Paint()..color = tint;
    for (int y = 0; y < n; y++) {
      for (int x = 0; x < n; x++) {
        if ((x + y).isEven) {
          canvas.drawRect(
              Rect.fromLTWH(rect.left + x * cell, rect.top + y * cell, cell, cell),
              p);
        }
      }
    }
  }

  void _drawTicTacGrid(
      Canvas canvas, Offset c, double box, Paint grid, Paint mark) {
    final left = c.dx - box / 2;
    final top = c.dy - box / 2;
    for (int i = 1; i <= 2; i++) {
      canvas.drawLine(Offset(left + box * i / 3, top),
          Offset(left + box * i / 3, top + box), grid);
      canvas.drawLine(Offset(left, top + box * i / 3),
          Offset(left + box, top + box * i / 3), grid);
    }
    canvas.drawCircle(c + Offset(-box * 0.32, -box * 0.32), box * 0.1, mark);
    canvas.drawCircle(c + Offset(box * 0.32, box * 0.32), box * 0.1, mark);
  }

  void _drawSudokuGrid(Canvas canvas, Offset c, double side, Paint p) {
    final rect = Rect.fromCenter(center: c, width: side, height: side);
    canvas.drawRect(rect, p);
    for (int i = 1; i < 3; i++) {
      canvas.drawLine(Offset(rect.left + side * i / 3, rect.top),
          Offset(rect.left + side * i / 3, rect.bottom), p);
      canvas.drawLine(Offset(rect.left, rect.top + side * i / 3),
          Offset(rect.right, rect.top + side * i / 3), p);
    }
  }

  void _draw2x2Tiles(
      Canvas canvas, Offset c, double r, Color p1, Color p2, int seed,
      {bool skipLast = false}) {
    final box = r * 0.7;
    final gap = r * 0.14;
    for (int i = 0; i < 4; i++) {
      if (skipLast && i == 3) continue;
      final row = i ~/ 2;
      final col = i % 2;
      final cx = c.dx + (col == 0 ? -1 : 1) * (box * 0.5 + gap * 0.5);
      final cy = c.dy + (row == 0 ? -1 : 1) * (box * 0.5 + gap * 0.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy), width: box, height: box),
            const Radius.circular(3)),
        Paint()..color = ((i + seed).isEven ? p1 : p2).withValues(alpha: 0.72),
      );
    }
  }

  void _drawCardPair(
      Canvas canvas, Offset c, double r, Color accent, Color secondary) {
    final back = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: c + Offset(-r * 0.25, r * 0.1), width: r * 0.9, height: r * 1.2),
      const Radius.circular(4),
    );
    final front = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: c + Offset(r * 0.22, -r * 0.08),
          width: r * 0.9,
          height: r * 1.2),
      const Radius.circular(4),
    );
    canvas.drawRRect(back, Paint()..color = secondary.withValues(alpha: 0.4));
    canvas.drawRRect(front, Paint()..color = ArcadeColors.bgElevated);
    canvas.drawRRect(
      front,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  void _drawStackedCards(
      Canvas canvas, Offset c, double r, Color p1, Color p2, Color p3,
      {required bool cascade}) {
    final dy = cascade ? r * 0.22 : 0.0;
    for (int i = -1; i <= 1; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: c + Offset(i * r * 0.28, i * dy),
                width: r * 0.74,
                height: r * 1.05),
            const Radius.circular(3)),
        Paint()..color = i == 1 ? p1 : (i == 0 ? p2 : p3),
      );
    }
  }

  void _drawCrown(Canvas canvas, Offset c, double r, Color color) {
    final star = Path()
      ..moveTo(c.dx - r * 0.78, c.dy + r * 0.48)
      ..lineTo(c.dx - r * 0.85, c.dy - r * 0.42)
      ..lineTo(c.dx - r * 0.28, c.dy)
      ..lineTo(c.dx, c.dy - r * 0.7)
      ..lineTo(c.dx + r * 0.28, c.dy)
      ..lineTo(c.dx + r * 0.85, c.dy - r * 0.42)
      ..lineTo(c.dx + r * 0.78, c.dy + r * 0.48)
      ..close();
    canvas.drawPath(star, Paint()..color = color);
  }

  void _drawDiamond(Canvas canvas, Offset c, double r, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r * 0.78, c.dy)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - r * 0.78, c.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawHeart(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy + r * 0.72)
      ..cubicTo(c.dx - r * 1.1, c.dy + r * 0.1, c.dx - r * 0.7, c.dy - r * 0.8,
          c.dx, c.dy - r * 0.25)
      ..cubicTo(c.dx + r * 0.7, c.dy - r * 0.8, c.dx + r * 1.1, c.dy + r * 0.1,
          c.dx, c.dy + r * 0.72);
    canvas.drawPath(p, Paint()..color = color);
  }

  void _drawSpade(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r * 0.75)
      ..cubicTo(c.dx + r * 1.0, c.dy - r * 0.1, c.dx + r * 0.7, c.dy + r * 0.65,
          c.dx, c.dy + r * 0.28)
      ..cubicTo(c.dx - r * 0.7, c.dy + r * 0.65, c.dx - r * 1.0, c.dy - r * 0.1,
          c.dx, c.dy - r * 0.75);
    canvas.drawPath(p, Paint()..color = color);
  }

  void _drawTriangle(Canvas canvas, Offset c, double r, Paint p) {
    final tri = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r * 0.86, c.dy + r * 0.72)
      ..lineTo(c.dx - r * 0.86, c.dy + r * 0.72)
      ..close();
    canvas.drawPath(tri, p);
  }

  void _drawBolt(Canvas canvas, Offset c, double r, Paint fill, Paint stroke) {
    final path = Path()
      ..moveTo(c.dx + r * 0.2, c.dy - r * 0.9)
      ..lineTo(c.dx - r * 0.45, c.dy + r * 0.08)
      ..lineTo(c.dx + r * 0.08, c.dy + r * 0.08)
      ..lineTo(c.dx - r * 0.2, c.dy + r * 0.9)
      ..lineTo(c.dx + r * 0.45, c.dy - r * 0.08)
      ..lineTo(c.dx - r * 0.08, c.dy - r * 0.08)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  void _drawHexRing(
      Canvas canvas, Offset c, double r, Paint stroke, Paint fill) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3 - math.pi / 2;
      final pt = c + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  void _drawArrow(
      Canvas canvas, Offset c, double r, bool up, Color color) {
    final dir = up ? -1.0 : 1.0;
    final path = Path()
      ..moveTo(c.dx, c.dy + dir * r)
      ..lineTo(c.dx + r * 0.7, c.dy - dir * r * 0.35)
      ..lineTo(c.dx - r * 0.7, c.dy - dir * r * 0.35)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawMaskIcon(
      Canvas canvas, Offset c, double r, Color p1, Color p2) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: c + Offset(-r * 0.28, -r * 0.1),
              width: r * 0.72,
              height: r * 0.92),
          Radius.circular(r * 0.3)),
      Paint()..color = p1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: c + Offset(r * 0.28, r * 0.15),
              width: r * 0.72,
              height: r * 0.92),
          Radius.circular(r * 0.3)),
      Paint()..color = p2,
    );
  }

  void _drawText(
      Canvas canvas, String text, Offset c, double fontSize, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: math.max(9, fontSize),
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _GameArtworkPainter oldDelegate) =>
      oldDelegate.meta.id != meta.id ||
      oldDelegate.theme.primary != theme.primary;
}
