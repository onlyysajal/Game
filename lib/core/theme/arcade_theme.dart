import 'package:flutter/material.dart';

/// Color tokens for the CYBUS futuristic gaming platform.
abstract final class ArcadeColors {
  static const Color bgDeep = Color(0xFF060913);
  static const Color bgSurface = Color(0xFF0F1528);
  static const Color bgElevated = Color(0xFF18203A);
  static const Color bgBoard = Color(0xFF0B1120);
  static const Color borderSubtle = Color(0x28FFFFFF);
  static const Color borderBright = Color(0x52FFFFFF);

  static const Color textPrimary = Color(0xFFF6F8FF);
  static const Color textSecondary = Color(0xFFA7B4D4);
  static const Color textMuted = Color(0xFF677599);

  static const Color cyan = Color(0xFF00E5FF);
  static const Color coral = Color(0xFFFF4D6D);
  static const Color amber = Color(0xFFFFB703);
  static const Color emerald = Color(0xFF2EE59D);
  static const Color violet = Color(0xFF9D4EDD);
  static const Color magenta = Color(0xFFFF2A85);
  static const Color electricBlue = Color(0xFF3A86FF);
  static const Color gold = Color(0xFFFFD166);

  static const List<Color> playerColors = <Color>[
    cyan,
    coral,
    amber,
    emerald,
  ];

  static const List<String> playerLabels = <String>[
    'P1',
    'P2',
    'P3',
    'P4',
  ];

  static const List<String> defaultPlayerNames = <String>[
    'Player 1',
    'Player 2',
    'Player 3',
    'Player 4',
  ];

  static Color playerColor(int index) {
    if (index < 0 || index >= playerColors.length) {
      return playerColors[0];
    }
    return playerColors[index];
  }

  static String playerName(int index, {bool isBot = false}) {
    if (isBot && index == 1) {
      return 'CYBUS Bot';
    }
    if (index < 0 || index >= defaultPlayerNames.length) {
      return 'Player ${index + 1}';
    }
    return defaultPlayerNames[index];
  }
}

/// App-wide Material 3 theme tuned for CYBUS.
abstract final class ArcadeTheme {
  static ThemeData build() {
    const colorScheme = ColorScheme.dark(
      primary: ArcadeColors.cyan,
      secondary: ArcadeColors.magenta,
      tertiary: ArcadeColors.amber,
      surface: ArcadeColors.bgSurface,
      onPrimary: ArcadeColors.bgDeep,
      onSecondary: ArcadeColors.textPrimary,
      onSurface: ArcadeColors.textPrimary,
      outline: ArcadeColors.borderSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ArcadeColors.bgDeep,
      splashFactory: InkSparkle.splashFactory,
      cardTheme: CardThemeData(
        color: ArcadeColors.bgSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: ArcadeColors.borderSubtle),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: ArcadeColors.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: ArcadeColors.textPrimary,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          color: ArcadeColors.textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        titleLarge: TextStyle(
          color: ArcadeColors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
        titleMedium: TextStyle(
          color: ArcadeColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
        bodyMedium: TextStyle(
          color: ArcadeColors.textSecondary,
          height: 1.35,
        ),
        labelLarge: TextStyle(
          color: ArcadeColors.textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
      dividerColor: ArcadeColors.borderSubtle,
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: ArcadeColors.bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ArcadeColors.bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: ArcadeColors.borderBright),
        ),
      ),
    );
  }
}
