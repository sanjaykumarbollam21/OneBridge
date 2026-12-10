import 'package:material_ui/material_ui.dart';

/// Source-of-truth warm espresso/caramel/sand palette per UX_SPEC.md Section 9.
class BeruColors {
  // Dark Theme Tokens
  static const Color darkCanvas = Color(0xFF1A120E);
  static const Color darkSurface = Color(0xFF3A2418);
  static const Color darkElevated = Color(0xFF48372D);
  static const Color darkSaddle = Color(0xFF6B4A2E);
  static const Color darkCaramel = Color(0xFFA88462);
  static const Color darkTextPrimary = Color(0xFFD5C4AE);
  static const Color darkTextSecondary = Color(0xFFB8A28A);
  static const Color darkTextMuted =
      Color(0xFF8C7662); // >=18sp / incidental only
  static const Color darkBorder = Color(0xFF4A4A46);
  static const Color darkSage = Color(0xFF78A36E);
  static const Color darkAmber = Color(0xFFDE8F3A);
  static const Color darkTerracotta = Color(0xFFDE725B);

  // Light Theme Tokens
  static const Color lightCanvas = Color(0xFFF3EBDD);
  static const Color lightSurface = Color(0xFFFAF6F0);
  static const Color lightElevated = Color(0xFFECE2D0);
  static const Color lightTextPrimary = Color(0xFF1A120E);
  static const Color lightTextSecondary = Color(0xFF3A2418);
  static const Color lightTextMuted = Color(0xFF6B4A2E);
  static const Color lightBorder = Color(0xFFD5C4AE);
  static const Color lightSage = Color(0xFF2E6126);
  static const Color lightAmber = Color(0xFF8A4D07);
  static const Color lightTerracotta = Color(0xFF9C2C1D);
}

class BeruPalette extends ThemeExtension<BeruPalette> {
  final Color canvas;
  final Color surface;
  final Color elevated;
  final Color saddle;
  final Color accent;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color border;
  final Color sage;
  final Color amber;
  final Color terracotta;
  final bool isDark;

  const BeruPalette({
    required this.canvas,
    required this.surface,
    required this.elevated,
    required this.saddle,
    required this.accent,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.sage,
    required this.amber,
    required this.terracotta,
    required this.isDark,
  });

  static const BeruPalette dark = BeruPalette(
    canvas: BeruColors.darkCanvas,
    surface: BeruColors.darkSurface,
    elevated: BeruColors.darkElevated,
    saddle: BeruColors.darkSaddle,
    accent: BeruColors.darkCaramel,
    onAccent: BeruColors.darkCanvas,
    textPrimary: BeruColors.darkTextPrimary,
    textSecondary: BeruColors.darkTextSecondary,
    textMuted: BeruColors.darkTextMuted,
    border: BeruColors.darkBorder,
    sage: BeruColors.darkSage,
    amber: BeruColors.darkAmber,
    terracotta: BeruColors.darkTerracotta,
    isDark: true,
  );

  static const BeruPalette light = BeruPalette(
    canvas: BeruColors.lightCanvas,
    surface: BeruColors.lightSurface,
    elevated: BeruColors.lightElevated,
    saddle: BeruColors.darkSaddle,
    accent: BeruColors.darkSaddle,
    onAccent: BeruColors.lightSurface,
    textPrimary: BeruColors.lightTextPrimary,
    textSecondary: BeruColors.lightTextSecondary,
    textMuted: BeruColors.lightTextMuted,
    border: BeruColors.lightBorder,
    sage: BeruColors.lightSage,
    amber: BeruColors.lightAmber,
    terracotta: BeruColors.lightTerracotta,
    isDark: false,
  );

  static BeruPalette of(BuildContext context) {
    return Theme.of(context).extension<BeruPalette>() ?? dark;
  }

  @override
  BeruPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? elevated,
    Color? saddle,
    Color? accent,
    Color? onAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? border,
    Color? sage,
    Color? amber,
    Color? terracotta,
    bool? isDark,
  }) {
    return BeruPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      elevated: elevated ?? this.elevated,
      saddle: saddle ?? this.saddle,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      border: border ?? this.border,
      sage: sage ?? this.sage,
      amber: amber ?? this.amber,
      terracotta: terracotta ?? this.terracotta,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  BeruPalette lerp(ThemeExtension<BeruPalette>? other, double t) {
    if (other is! BeruPalette) return this;
    return BeruPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      elevated: Color.lerp(elevated, other.elevated, t)!,
      saddle: Color.lerp(saddle, other.saddle, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      border: Color.lerp(border, other.border, t)!,
      sage: Color.lerp(sage, other.sage, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      terracotta: Color.lerp(terracotta, other.terracotta, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

class BeruTheme {
  static ThemeData dark() {
    const p = BeruPalette.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: p.canvas,
      colorScheme: ColorScheme.dark(
        primary: p.accent,
        onPrimary: p.onAccent,
        secondary: p.saddle,
        onSecondary: p.textPrimary,
        surface: p.surface,
        onSurface: p.textPrimary,
        error: p.terracotta,
        onError: p.canvas,
        outline: p.border,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          minimumSize: const Size(48, 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.border),
          minimumSize: const Size(48, 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.elevated,
        hintStyle: TextStyle(color: p.textSecondary),
        labelStyle: TextStyle(color: p.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.accent, width: 1.5),
        ),
      ),
      textTheme: TextTheme(
        headlineMedium:
            TextStyle(color: p.textPrimary, fontWeight: FontWeight.w700),
        titleLarge:
            TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600),
        titleMedium:
            TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: p.textPrimary),
        bodyMedium: TextStyle(color: p.textPrimary),
        bodySmall: TextStyle(color: p.textSecondary),
      ),
      extensions: const [p],
    );
  }

  static ThemeData light() {
    const p = BeruPalette.light;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: p.canvas,
      colorScheme: ColorScheme.light(
        primary: p.accent,
        onPrimary: p.onAccent,
        secondary: BeruColors.darkCaramel,
        onSecondary: p.textPrimary,
        surface: p.surface,
        onSurface: p.textPrimary,
        error: p.terracotta,
        onError: p.surface,
        outline: p.border,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          minimumSize: const Size(48, 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      extensions: const [p],
    );
  }
}
