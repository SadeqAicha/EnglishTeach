import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design system calqué sur le design page-refresh
// Couleurs transposées depuis les tokens oklch du CSS
// ─────────────────────────────────────────────────────────────────────────────

class AppTheme {
  // ── Core palette ────────────────────────────────────────────────────────────
  /// oklch(0.58 0.155 243) → bleu primaire
  static const Color primary = Color(0xFF3B82C4);

  /// oklch(0.42 0.14 255) → bleu profond (textes, icônes)
  static const Color primaryDark = Color(0xFF1E3A8A);

  /// oklch(0.972 0.016 236) → fond général très clair
  static const Color background = Color(0xFFF0F6FC);

  /// Blanc pur — surface des cards
  static const Color surface = Colors.white;

  /// oklch(0.935 0.035 234) → fond secondaire (chips, badges)
  static const Color secondary = Color(0xFFDCEEFA);

  /// oklch(0.948 0.022 236) → fond muted
  static const Color muted = Color(0xFFE8F3FA);

  /// oklch(0.54 0.035 250) → texte secondaire
  static const Color mutedForeground = Color(0xFF64748B);

  /// oklch(0.89 0.035 234) → bordures
  static const Color border = Color(0xFFCCE4F5);

  /// oklch(0.62 0.15 158) → succès
  static const Color success = Color(0xFF22C55E);
  static const Color successSoft = Color(0xFFDCFCE7);

  /// oklch(0.6 0.21 25) → destructif
  static const Color destructive = Color(0xFFEF4444);
  static const Color destructiveSoft = Color(0xFFFEE2E2);

  // ── Gradient header (3 stops comme page-refresh) ────────────────────────────
  /// oklch(0.52 0.16 250) → oklch(0.62 0.15 238) → oklch(0.76 0.12 222)
  static const LinearGradient headerGradient = LinearGradient(
    colors: [Color(0xFF2563EB), Color(0xFF3B82F6), Color(0xFF60A5FA)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.55, 1.0],
  );

  // ── Accent colors (conservés) ───────────────────────────────────────────────
  static const Color accentGrammar     = Color(0xFF5C6BC0);
  static const Color accentVocabulary  = Color(0xFFEF5350);
  static const Color accentConjugation = Color(0xFF26A69A);
  static const Color accentSpelling    = Color(0xFFFFA726);
  static const Color accentQuiz        = Color(0xFF22C55E);
  static const Color accentAnnounce    = Color(0xFFAB47BC);
  static const Color accentDialogue    = Color(0xFF66BB6A);
  static const Color accentReading     = Color(0xFFAB47BC);

  // ── Quiz dark background ──────────────────────────────────────────────────
  /// Fond sombre utilisé dans les écrans quiz/preview
  static const Color quizDarkBg = Color(0xFF0D1B2A);

  // ── Empty state icon ──────────────────────────────────────────────────────
  /// Couleur des icônes dans les états vides (listes sans contenu)
  static const Color emptyIcon = Color(0xFFB3E5FC);

  // ── Warning (banner, verrou publié) ──────────────────────────────────────
  static const Color warningBg         = Color(0xFFFFF3CD);
  static const Color warningBorder     = Color(0xFFFFE08A);
  static const Color warningForeground = Color(0xFF856404);

  // ── Surface alternative (sélection classe, audience) ─────────────────────
  static const Color surfaceAlt        = Color(0xFFF5F9FF);
  static const Color surfaceAltAccent  = Color(0xFFE3F2FD);
  static const Color surfaceSuccess    = Color(0xFFE8F5E9);

  // ── Score success (vert alternatif pour scores élevés) ───────────────────
  static const Color scoreHigh = Color(0xFF43A047);

  // ── Rétrocompat ─────────────────────────────────────────────────────────────
  /// Ancienne constante conservée pour compatibilité (announcement_sheet, etc.)
  static const Color cardShadow = Color(0x1A1E3A8A);

  // ── Shadow ───────────────────────────────────────────────────────────────────
  /// Shadow douce, calquée sur --shadow-soft du CSS
  static const List<BoxShadow> softShadow = [
    BoxShadow(color: Color(0x0F1E3A8A), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x281E3A8A), blurRadius: 20, spreadRadius: -8, offset: Offset(0, 6)),
  ];

  /// Shadow élevée pour le header
  static const List<BoxShadow> elevatedShadow = [
    BoxShadow(color: Color(0x592563EB), blurRadius: 40, spreadRadius: -18, offset: Offset(0, 18)),
  ];

  /// Glow pour les boutons hero
  static const List<BoxShadow> glowShadow = [
    BoxShadow(color: Color(0x8C3B82F6), blurRadius: 30, spreadRadius: -10, offset: Offset(0, 12)),
  ];

  // ── MaterialTheme ────────────────────────────────────────────────────────────
  static ThemeData get theme => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
      surface: background,
    ).copyWith(
      primary: primary,
      onPrimary: Colors.white,
      secondary: secondary,
      onSecondary: primaryDark,
      surface: background,
      onSurface: primaryDark,
      error: destructive,
    ),
    scaffoldBackgroundColor: background,

    // ── AppBar ────────────────────────────────────────────────────────────────
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: primaryDark,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      titleTextStyle: TextStyle(
        color: primaryDark,
        fontSize: 20,
        fontWeight: FontWeight.bold,
        letterSpacing: -0.3,
      ),
      iconTheme: IconThemeData(color: primary),
    ),

    // ── Card ──────────────────────────────────────────────────────────────────
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      margin: EdgeInsets.zero,
    ),

    // ── Filled Button (hero) ──────────────────────────────────────────────────
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: -0.2),
      ),
    ),

    // ── Elevated Button ───────────────────────────────────────────────────────
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: primaryDark,
        elevation: 0,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        side: const BorderSide(color: border, width: 1.5),
      ),
    ),

    // ── Outlined Button ───────────────────────────────────────────────────────
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: primary,
        side: const BorderSide(color: primary, width: 1.5),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
      ),
    ),

    // ── Input ─────────────────────────────────────────────────────────────────
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: border, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: destructive, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: destructive, width: 2),
      ),
      labelStyle: TextStyle(color: mutedForeground, fontWeight: FontWeight.w600),
      hintStyle: TextStyle(color: mutedForeground),
    ),

    // ── Chip ─────────────────────────────────────────────────────────────────
    chipTheme: ChipThemeData(
      backgroundColor: secondary,
      labelStyle: const TextStyle(
          color: primaryDark, fontWeight: FontWeight.w700, fontSize: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    ),

    // ── FAB ──────────────────────────────────────────────────────────────────
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20))),
    ),

    // ── Divider ──────────────────────────────────────────────────────────────
    dividerTheme: const DividerThemeData(color: border, thickness: 1),

    // ── ListTile ─────────────────────────────────────────────────────────────
    listTileTheme: const ListTileThemeData(
      tileColor: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16))),
    ),

    // ── Bottom sheet ─────────────────────────────────────────────────────────
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),

    // ── Dialog ───────────────────────────────────────────────────────────────
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(28))),
      elevation: 0,
    ),

    // ── Popup Menu (3-dots & dropdown menus) ─────────────────────────────────
    popupMenuTheme: PopupMenuThemeData(
      position: PopupMenuPosition.under,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: const Color(0x260F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: border, width: 1),
      ),
      textStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: primaryDark,
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
    ),

    // ── Typography ────────────────────────────────────────────────────────────
    textTheme: const TextTheme(
      displayLarge: TextStyle(
          color: primaryDark, fontWeight: FontWeight.bold, letterSpacing: -0.5),
      headlineLarge: TextStyle(
          color: primaryDark, fontWeight: FontWeight.bold, letterSpacing: -0.4),
      headlineMedium: TextStyle(
          color: primaryDark, fontWeight: FontWeight.bold, letterSpacing: -0.3),
      titleLarge: TextStyle(
          color: primaryDark, fontWeight: FontWeight.bold, letterSpacing: -0.2),
      titleMedium: TextStyle(
          color: primaryDark, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(color: primaryDark, height: 1.5),
      bodyMedium: TextStyle(color: mutedForeground, height: 1.5),
      labelLarge: TextStyle(
          color: primaryDark, fontWeight: FontWeight.bold, letterSpacing: -0.1),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Constante globale pour accéder aux ombres depuis n'importe où
// ─────────────────────────────────────────────────────────────────────────────

extension AppShadows on BoxDecoration {
  static BoxDecoration card({Color? color}) => BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppTheme.softShadow,
      );
}
