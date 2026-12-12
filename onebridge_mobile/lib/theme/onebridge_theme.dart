import 'package:material_ui/material_ui.dart';

/// Warm Sand / Caramel / Espresso palette from the OneBridge Figma redesign.
class BeruColors {
  // Dark Theme Tokens (Distinct Warm Charcoal + Soft Muted Caramel)
  static const Color darkCanvas = Color(0xFF1E1B19);
  static const Color darkSurface = Color(0xFF2B2724);
  static const Color darkElevated = Color(0xFF38322E);
  static const Color darkSaddle = Color(0xFF453C36);
  static const Color darkCaramel = Color(0xFFC29B78);
  static const Color darkOnAccent = Color(0xFF1C1816);
  static const Color darkTextPrimary = Color(0xFFF3ECE4);
  static const Color darkTextSecondary = Color(0xFFD4C9BE);
  static const Color darkTextMuted = Color(0xFFA99D92);
  static const Color darkBorder = Color(0xFF4A423C);
  static const Color darkSage = Color(0xFF87AF84);
  static const Color darkAmber = Color(0xFFCFA26E);
  static const Color darkTerracotta = Color(0xFFC97F70);

  // Light Theme Tokens (Figma mobile-app.css / desktop-app.css — preserved)
  static const Color lightCanvas = Color(0xFFFBF8F2);
  static const Color lightSurface = Color(0xFFFFFDF9);
  static const Color lightElevated = Color(0xFFF1E9DF);
  static const Color lightSaddle = Color(0xFF271B16);
  static const Color lightCaramel = Color(0xFFB8733E);
  static const Color lightTextPrimary = Color(0xFF2B2521);
  static const Color lightTextSecondary = Color(0xFF7E7269);
  static const Color lightTextMuted = Color(0xFF9A8B7F);
  static const Color lightBorder = Color(0xFFE2D9D0);
  static const Color lightSage = Color(0xFF547060);
  static const Color lightAmber = Color(0xFFB8733E);
  static const Color lightTerracotta = Color(0xFF9A4B3F);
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
    onAccent: BeruColors.darkOnAccent,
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
    saddle: BeruColors.lightSaddle,
    accent: BeruColors.lightCaramel,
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
    return Theme.of(context).extension<BeruPalette>() ?? light;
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
  static ThemeData dark() => _build(BeruPalette.dark);

  static ThemeData light() => _build(BeruPalette.light);

  static ThemeData _build(BeruPalette p) {
    final scheme = p.isDark
        ? ColorScheme.dark(
            primary: p.accent,
            onPrimary: p.onAccent,
            secondary: p.saddle,
            onSecondary: p.textPrimary,
            surface: p.surface,
            onSurface: p.textPrimary,
            error: p.terracotta,
            onError: p.canvas,
            outline: p.border,
            outlineVariant: p.border.withValues(alpha: 0.45),
          )
        : ColorScheme.light(
            primary: p.saddle,
            onPrimary: p.onAccent,
            secondary: p.accent,
            onSecondary: p.onAccent,
            surface: p.surface,
            onSurface: p.textPrimary,
            error: p.terracotta,
            onError: p.surface,
            outline: p.border,
            outlineVariant: p.border.withValues(alpha: 0.55),
          );

    return ThemeData(
      useMaterial3: true,
      brightness: p.isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.canvas,
      colorScheme: scheme,
      dividerColor: p.border.withValues(alpha: p.isDark ? 0.65 : 0.55),
      dividerTheme: DividerThemeData(
        color: p.border.withValues(alpha: p.isDark ? 0.65 : 0.55),
        thickness: 0.75,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: p.isDark ? 2.0 : 0,
        shadowColor: p.isDark ? Colors.black.withValues(alpha: 0.42) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: p.border.withValues(alpha: p.isDark ? 0.68 : 1.0),
            width: 1,
          ),
        ),
      ),
      switchTheme: p.isDark
          ? SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return p.onAccent;
                return p.textSecondary;
              }),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return p.accent;
                return p.elevated;
              }),
              trackOutlineColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return Colors.transparent;
                }
                return p.border;
              }),
            )
          : null,
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.isDark ? p.accent : p.saddle,
          foregroundColor: p.onAccent,
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.border),
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.elevated,
        hintStyle: TextStyle(color: p.textSecondary),
        labelStyle: TextStyle(color: p.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.accent, width: 1.5),
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.6,
        ),
        titleLarge: TextStyle(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(color: p.textPrimary),
        bodyMedium: TextStyle(color: p.textPrimary),
        bodySmall: TextStyle(color: p.textSecondary),
      ),
      extensions: [p],
    );
  }
}
