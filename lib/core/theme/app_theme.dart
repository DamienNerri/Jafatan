import 'package:material_ui/material_ui.dart';

/// Couleurs de la charte « Build your Future » (Figma, page 1 : clair et sombre).
///
/// Accès dans un widget : `AppColors.of(context).primary`.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const new({
    required this.primary,
    required this.onPrimary,
    required this.gradientStart,
    required this.accent,
    required this.primarySoft,
    required this.onPrimarySoft,
    required this.background,
    required this.surface,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
  });

  /// Vert principal : boutons, jour sélectionné, carte séance, courbe.
  final Color primary;

  /// Texte et icônes posés sur [primary].
  final Color onPrimary;

  /// Départ du dégradé de marque (l'arrivée est [accent]).
  final Color gradientStart;
  final Color accent;

  /// Fond vert pâle des pastilles (« 1 850 kcal », avatar…) et son texte.
  final Color primarySoft;
  final Color onPrimarySoft;

  final Color background;

  /// Fond des cartes du planning et des cases du sélecteur de jour.
  final Color surface;
  final Color border;
  final Color text;
  final Color textSecondary;
  final Color textMuted;

  static const light = AppColors(
    primary: Color(0xFF059669),
    onPrimary: Color(0xFFFFFFFF),
    gradientStart: Color(0xFF047857),
    accent: Color(0xFF10B981),
    primarySoft: Color(0xFFD1FAE5),
    onPrimarySoft: Color(0xFF047857),
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF1F5F9),
    border: Color(0xFFE2E8F0),
    text: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF94A3B8),
  );

  static const dark = AppColors(
    primary: Color(0xFF34D399),
    onPrimary: Color(0xFF0B1220),
    gradientStart: Color(0xFF2DD4BF),
    accent: Color(0xFF6EE7B7),
    // Pas de vert pâle dans la charte sombre : teinte verte foncée pour garder le contraste.
    primarySoft: Color(0xFF123B33),
    onPrimarySoft: Color(0xFF6EE7B7),
    background: Color(0xFF0B1220),
    surface: Color(0xFF162033),
    border: Color(0xFF26334B),
    text: Color(0xFFF8FAFC),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
  );

  static AppColors of(BuildContext context) => Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      primary: mix(primary, other.primary),
      onPrimary: mix(onPrimary, other.onPrimary),
      gradientStart: mix(gradientStart, other.gradientStart),
      accent: mix(accent, other.accent),
      primarySoft: mix(primarySoft, other.primarySoft),
      onPrimarySoft: mix(onPrimarySoft, other.onPrimarySoft),
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      border: mix(border, other.border),
      text: mix(text, other.text),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
    );
  }
}

/// Thèmes clair et sombre. Titres en Poppins SemiBold, interface en Inter (charte Figma).
abstract final class AppTheme {
  static const _poppins = 'Poppins';
  static const _inter = 'Inter';

  static final ThemeData light = _build(AppColors.light, Brightness.light);
  static final ThemeData dark = _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: c.primary, brightness: brightness).copyWith(
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primarySoft,
      onPrimaryContainer: c.onPrimarySoft,
      surface: c.background,
      onSurface: c.text,
      onSurfaceVariant: c.textSecondary,
      surfaceContainerHighest: c.surface,
      outline: c.textMuted,
      outlineVariant: c.border,
    );

    TextStyle poppins(double size) =>
        TextStyle(fontFamily: _poppins, fontSize: size, fontWeight: FontWeight.w600, color: c.text);
    TextStyle inter(double size, FontWeight weight, [Color? color]) =>
        TextStyle(fontFamily: _inter, fontSize: size, fontWeight: weight, color: color ?? c.text);

    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      fontFamily: _inter,
      extensions: [c],
      textTheme: TextTheme(
        displaySmall: poppins(32), // poids actuel
        headlineMedium: poppins(26), // titre de recette
        headlineSmall: poppins(24), // « Bonjour … »
        titleLarge: poppins(18), // titres de section
        titleMedium: inter(15, FontWeight.w600), // titre de carte
        titleSmall: inter(14, FontWeight.w600),
        bodyLarge: inter(15, FontWeight.w400),
        bodyMedium: inter(14, FontWeight.w400),
        bodySmall: inter(12, FontWeight.w400, c.textSecondary),
        labelLarge: inter(13, FontWeight.w600),
        labelMedium: inter(12, FontWeight.w500, c.textSecondary),
        labelSmall: inter(11, FontWeight.w500, c.textMuted),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.text,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: poppins(18),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(color: c.border, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
    );
  }
}
