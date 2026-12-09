import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/game_meta.dart';

/// Distinct visual background pattern motif for each individual game.
enum GamePatternStyle {
  hexMesh,
  starfield,
  circuitGrid,
  rippleRings,
  diagonalBands,
  cardDiamonds,
  pitchLines,
  pixelMatrix,
  tribalDots,
  auroraWaves,
}

/// Unique visual identity (colors, ambient gradient, pattern motif) per game.
class GameVisualTheme {
  const GameVisualTheme({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.bgTop,
    required this.bgBottom,
    required this.pattern,
    required this.patternAngle,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color bgTop;
  final Color bgBottom;
  final GamePatternStyle pattern;
  final double patternAngle;

  LinearGradient get cardGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          bgTop,
          Color.lerp(bgBottom, primary, 0.14)!,
        ],
      );

  LinearGradient get bannerGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          primary.withValues(alpha: 0.28),
          secondary.withValues(alpha: 0.18),
          bgBottom,
        ],
      );
}

/// Generates a unique, non-repeating color palette, background gradient, and
/// pattern motif for every single one of the 105 games in CYBUS.
abstract final class GameThemes {
  static final Map<GameId, GameVisualTheme> _cache = <GameId, GameVisualTheme>{};

  static const List<List<Color>> _curatedPalettes = <List<Color>>[
    <Color>[Color(0xFF00E5FF), Color(0xFF3A86FF), Color(0xFF72EFDD)],
    <Color>[Color(0xFFFF4D6D), Color(0xFFFFB703), Color(0xFFFF8FA3)],
    <Color>[Color(0xFF2EE59D), Color(0xFF00B4D8), Color(0xFF80ED99)],
    <Color>[Color(0xFF9D4EDD), Color(0xFFFF2A85), Color(0xFFC77DFF)],
    <Color>[Color(0xFFFFB703), Color(0xFFFB5607), Color(0xFFFFD166)],
    <Color>[Color(0xFF4CC9F0), Color(0xFF4361EE), Color(0xFF7209B7)],
    <Color>[Color(0xFFF72585), Color(0xFF4CC9F0), Color(0xFFFF9E00)],
    <Color>[Color(0xFF06D6A0), Color(0xFF118AB2), Color(0xFFFFD166)],
    <Color>[Color(0xFFFF595E), Color(0xFFFFCA3A), Color(0xFF8AC926)],
    <Color>[Color(0xFF00F5D4), Color(0xFF9B5DE5), Color(0xFFF15BB5)],
    <Color>[Color(0xFF38B000), Color(0xFF70E000), Color(0xFF00BBF9)],
    <Color>[Color(0xFFFF6B6B), Color(0xFF4ECDC4), Color(0xFFFFE66D)],
    <Color>[Color(0xFF5E60CE), Color(0xFF64DFDF), Color(0xFF80FFDB)],
    <Color>[Color(0xFFFF9F1C), Color(0xFF2EC4B6), Color(0xFFE71D36)],
    <Color>[Color(0xFFE0AAFF), Color(0xFF48CAE4), Color(0xFFFF4D6D)],
  ];

  static GameVisualTheme of(GameId id) {
    return _cache.putIfAbsent(id, () => _buildFor(id));
  }

  static GameVisualTheme _buildFor(GameId id) {
    final meta = GameCatalog.byId(id);
    final idx = id.index;
    final basePalette = _curatedPalettes[idx % _curatedPalettes.length];

    // Shift hue uniquely per game index so all 105 games have distinct colors.
    final hueShift = ((idx * 29) % 360).toDouble();
    final primary = _shiftColor(
      Color.lerp(meta.accentColor, basePalette[0], 0.55)!,
      hueShift * 0.22,
    );
    final secondary = _shiftColor(
      Color.lerp(meta.secondaryColor, basePalette[1], 0.55)!,
      (hueShift * 0.31 + 18) % 360,
    );
    final tertiary = basePalette[2];

    final bgTop = Color.lerp(const Color(0xFF070A16), primary, 0.13)!;
    final bgBottom = Color.lerp(const Color(0xFF090C1A), secondary, 0.11)!;

    final patterns = GamePatternStyle.values;
    final pattern = patterns[(idx * 3 + meta.category.index) % patterns.length];
    final angle = ((idx * 17) % 90) * (math.pi / 180.0);

    return GameVisualTheme(
      primary: primary,
      secondary: secondary,
      tertiary: tertiary,
      bgTop: bgTop,
      bgBottom: bgBottom,
      pattern: pattern,
      patternAngle: angle,
    );
  }

  static Color _shiftColor(Color color, double degrees) {
    final hsl = HSLColor.fromColor(color);
    final shiftedHue = (hsl.hue + degrees) % 360.0;
    return hsl
        .withHue(shiftedHue)
        .withSaturation(hsl.saturation.clamp(0.62, 0.96))
        .withLightness(hsl.lightness.clamp(0.52, 0.68))
        .toColor();
  }
}
